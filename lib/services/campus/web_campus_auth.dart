import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'jwgl_client.dart' show CampusException;
import 'web_campus_client.dart';
import 'web_campus_session.dart';

typedef _AccountSession = ({String user, String id});

/// 浏览器的就绪会话和待验证会话分开保存。账号变化时，旧请求不能回写或交付结果。
class WebCampusAuth {
  static const _sid = 'web_campus_sid';
  static const _owner = 'web_campus_sid_user';
  static const _savedAt = 'web_campus_sid_at';
  static const _ttl = Duration(hours: 12);

  _AccountSession? _active;
  _AccountSession? _pending;
  int _generation = 0;
  Future<_AccountSession>? _recovering;
  String? _recoveringUser;

  void _check(int generation) {
    if (generation != _generation) throw CampusException('登录状态已变化，请重试');
  }

  void _invalidate() {
    _generation++;
    _recovering = null;
    _recoveringUser = null;
    cancelPending();
  }

  void cancelPending() {
    final pending = _pending;
    _pending = null;
    if (pending != null) unawaited(WebCampusProxy.logout(pending.id));
  }

  void clear() {
    _invalidate();
    final old = _active;
    _active = null;
    if (old != null) unawaited(WebCampusProxy.logout(old.id));
    unawaited(_save(null, _generation));
  }

  Future<void> _save(_AccountSession? next, int generation) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (generation != _generation || _active != next) return;
      // 同一轮事件循环发起三个写入，避免异步操作之间混入另一个账号。
      await Future.wait(next == null
          ? [prefs.remove(_sid), prefs.remove(_owner), prefs.remove(_savedAt)]
          : [
              prefs.setString(_sid, next.id),
              prefs.setString(_owner, next.user),
              prefs.setString(_savedAt, DateTime.now().toIso8601String()),
            ]);
    } catch (_) {
      // 浏览器限制本地存储时，当前页面仍可使用内存会话。
    }
  }

  Future<_AccountSession> _activate(
      _AccountSession next, int generation) async {
    _check(generation);
    final previous = _active;
    _active = next;
    if (previous != null && previous.id != next.id) {
      unawaited(WebCampusProxy.logout(previous.id));
    }
    await _save(next, generation);
    _check(generation);
    return next;
  }

  Future<WebLoginStart> begin(String username, String password) async {
    _invalidate();
    final generation = _generation;
    final user = username.trim();
    final result = await WebCampusProxy.startLogin(user, password);
    if (generation != _generation) {
      unawaited(WebCampusProxy.logout(result.sessionId));
      _check(generation);
    }
    final next = (user: user, id: result.sessionId);
    if (result.loggedIn) {
      await _activate(next, generation);
    } else {
      _pending = next;
    }
    return result;
  }

  Future<void> submit(String code) async {
    final next = _pending;
    if (next == null || code.trim().isEmpty) throw CampusException('请重新登录');
    final generation = _generation;
    await WebCampusProxy.submitCaptcha(next.id, code.trim());
    _check(generation);
    if (_pending != next) throw CampusException('验证码已取消');
    _pending = null;
    await _activate(next, generation);
  }

  Future<_AccountSession> _obtain(
      String user, String password, int generation, _AccountSession? rejected) {
    _check(generation);
    final current = _active;
    if (user.isEmpty ||
        (current != null && current.user != user) ||
        (_recoveringUser != null && _recoveringUser != user) ||
        (_pending != null && _pending!.user != user)) {
      throw CampusException('当前登录账号与查询账号不一致，请重新登录');
    }
    if (current != null && current != rejected) return Future.value(current);
    if (_recoveringUser == user && _recovering != null) return _recovering!;
    _recoveringUser = user;
    return _recovering =
        _recover(user, password, generation, rejected).whenComplete(() {
      if (generation == _generation) {
        _recovering = null;
        _recoveringUser = null;
      }
    });
  }

  Future<_AccountSession> _recover(String user, String password, int generation,
      _AccountSession? rejected) async {
    var candidate = rejected;
    if (candidate == null) {
      final prefs = await SharedPreferences.getInstance();
      _check(generation);
      final owner = prefs.getString(_owner);
      final id = prefs.getString(_sid);
      if (owner != user || id == null || id.isEmpty) {
        throw CampusException('登录已过期，请重新登录', needRelogin: true);
      }
      candidate = (user: user, id: id);
      final at = DateTime.tryParse(prefs.getString(_savedAt) ?? '');
      if (at != null && DateTime.now().difference(at) < _ttl) {
        final state = await WebCampusProxy.probe(id);
        _check(generation);
        if (state == SessionProbe.alive) {
          return _activate(candidate, generation);
        }
        if (state == SessionProbe.unreachable) {
          throw CampusException('网络异常，请稍后重试');
        }
      }
    }

    final state = await WebCampusProxy.refresh(candidate.id);
    _check(generation);
    if (state == SessionProbe.alive) return _activate(candidate, generation);
    if (state == SessionProbe.unreachable) throw CampusException('网络异常，请稍后重试');
    // 只在同一账号原有会话明确过期时尝试一次恢复，不借用其他账号的密码。
    if (password.isNotEmpty && _pending == null) {
      final result = await WebCampusProxy.startLogin(user, password);
      if (generation != _generation || !result.loggedIn) {
        unawaited(WebCampusProxy.logout(result.sessionId));
        _check(generation);
      } else {
        return _activate((user: user, id: result.sessionId), generation);
      }
    }
    _active = null;
    await _save(null, generation);
    throw CampusException('登录已过期，请重新登录', needRelogin: true);
  }

  Future<T> query<T>(String username, String password,
      Future<T> Function(WebCampusSession) run) async {
    final user = username.trim();
    final generation = _generation;
    var session = await _obtain(user, password, generation, null);
    for (var attempt = 0;; attempt++) {
      _check(generation);
      try {
        final result = await run(WebCampusSession(session.id));
        _check(generation);
        if (_active != session) throw CampusException('登录状态已变化，请重试');
        return result;
      } on CampusException catch (error) {
        if (attempt > 0 || !error.needRelogin) rethrow;
        session = await _obtain(user, password, generation, session);
      }
    }
  }
}
