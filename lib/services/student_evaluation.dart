import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum StudentEvaluationKind {
  counselor('辅导员评测', '辅导员'),
  adviser('班主任测评', '班主任');

  const StudentEvaluationKind(this.label, this.role);
  final String label;
  final String role;
}

class EvaluationCredentials {
  const EvaluationCredentials(this.account, this.password);

  final String account;
  final String password;

  static const _storage = FlutterSecureStorage();
  static const _key = 'student_evaluation.credentials';

  static Future<EvaluationCredentials?> load() async {
    final data = await _storage.read(key: _key);
    if (data == null) return null;
    final decoded = jsonDecode(data);
    if (decoded case [final String account, final String password]
        when account.isNotEmpty && password.isNotEmpty) {
      return EvaluationCredentials(account, password);
    }
    return null;
  }

  Future<void> save() =>
      _storage.write(key: _key, value: jsonEncode([account, password]));

  static Future<void> forget() => _storage.delete(key: _key);
}

typedef EvaluationCriterion = ({String title, int max, int? current});

class EvaluationForm {
  const EvaluationForm({
    required this.signature,
    required this.kind,
    required this.term,
    required this.target,
    required this.criteria,
  });

  final String signature;
  final StudentEvaluationKind kind;
  final String term;
  final String target;
  final List<EvaluationCriterion> criteria;

  static EvaluationForm fromJson(Map<String, dynamic> json) {
    return EvaluationForm(
      signature: json['signature'] as String,
      kind: StudentEvaluationKind.values.byName(json['kind'] as String),
      term: json['term'] as String,
      target: json['target'] as String,
      criteria: [
        for (final row in json['criteria'] as List<dynamic>)
          (
            title: row['title'] as String,
            max: row['max'] as int,
            current: row['current'] as int?,
          ),
      ],
    );
  }

  int get maximum => criteria.fold(0, (sum, item) => sum + item.max);

  /// 按各项满分的比例分配整数，余数由比例小数最大的项补足。
  List<int> distribute(int total) {
    RangeError.checkValueInInterval(total, 0, maximum, 'total');
    final max = maximum;
    final shares = [for (final item in criteria) item.max * total];
    final scores = [for (final share in shares) share ~/ max];
    final order = List.generate(scores.length, (index) => index)
      ..sort((a, b) {
        final remainder = (shares[b] % max).compareTo(shares[a] % max);
        return remainder != 0 ? remainder : a.compareTo(b);
      });
    final remaining = total - scores.fold<int>(0, (sum, score) => sum + score);
    for (final index in order.take(remaining)) {
      scores[index]++;
    }
    return scores;
  }
}

abstract final class StudentEvaluationPortal {
  static const host = 'wxstu.cwxu.edu.cn';
  static final home = Uri.https(host, '/mobile/default.aspx');

  static bool allows(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host == host &&
      uri.port == 443 &&
      uri.userInfo.isEmpty;

  static String command(String action, [Object? data]) =>
      '$_bridge(${jsonEncode(action)}, ${jsonEncode(data)})';

  static Map<String, dynamic> decode(Object value) {
    Object? decoded = jsonDecode(value as String);
    // Android serializes a JS string again. WKWebView returns the raw string.
    if (decoded is String) decoded = jsonDecode(decoded);
    return decoded as Map<String, dynamic>;
  }

  // Operate only on the portal DOM. ASP.NET retains its session, view state
  // and actual save button, including its validation and confirmation.
  static const _bridge = r'''
((action, data) => {
  const result = (value) => JSON.stringify(value);
  const origin = 'https://wxstu.cwxu.edu.cn';
  if (location.origin !== origin) return result({page: 'unknown'});
  const loginStamp = 'xiyuan-evaluation-login';
  const readStamp = () => {
    try { return sessionStorage.getItem(loginStamp); } catch (_) { return null; }
  };

  const text = (value) => (value || '').replace(/\s+/g, ' ').trim();
  const types = [
    ['counselor', '辅导员', /^辅导员[评测]{2}$/],
    ['adviser', '班主任', /^班主任[评测]{2}$/]
  ];
  const pages = new Map([
    ['/mobile/rsbulid/r_3_3_st_fdyue.aspx', 'counselor'],
    ['/mobile/rsbulid/r_3_3_st_bzrcp.aspx', 'adviser']
  ]);
  const visible = (el) => el && el.getClientRects().length > 0 &&
    el.ownerDocument.defaultView.getComputedStyle(el).visibility === 'visible';
  const controls = (doc) => Array.from(doc.querySelectorAll(
    'button,input[type=submit],input[type=button],input[type=image],a'
  )).filter(visible);
  const label = (el) => text(el.value || el.innerText || el.alt || el.title);
  const docs = [document];
  for (const doc of docs) {
    for (const frame of doc.querySelectorAll('iframe,frame')) {
      try {
        if (visible(frame) && frame.contentDocument?.location.origin === origin) {
          docs.push(frame.contentDocument);
        }
      } catch (_) {}
    }
  }

  const login = docs.find((doc) =>
    doc.location.pathname.toLowerCase() === '/mobile/login.aspx' &&
    doc.getElementById('userbh') && doc.getElementById('pas1s') &&
    doc.getElementById('vcode'));
  if (login) {
    const verification = login.getElementById('vcode');
    if (action === 'captchaImage' || action === 'fillCaptcha') {
      if (verification.value.trim()) return result({state: 'occupied'});
      const img = login.getElementById('Image1');
      if (!img?.complete || img.naturalWidth !== 104 || img.naturalHeight !== 20) {
        return result({state: 'unavailable'});
      }
      const source = new URL(img.currentSrc || img.src, login.URL);
      if (source.origin !== origin || source.pathname.toLowerCase() !== '/vcode.aspx') {
        return result({state: 'unavailable'});
      }
      try {
        // Use the challenge already displayed in this WebView. Fetching it
        // separately could change the answer active for this login session.
        const canvas = login.createElement('canvas');
        canvas.width = img.naturalWidth;
        canvas.height = img.naturalHeight;
        canvas.getContext('2d').drawImage(img, 0, 0);
        const png = canvas.toDataURL('image/png').split(',')[1];
        if (action === 'captchaImage') return result({state: 'ready', png});
        if (png !== data.png || !/^\d{4}$/.test(data.code)) {
          return result({state: 'changed'});
        }
        verification.value = data.code;
        return result({state: 'filled'});
      } catch (_) {
        return result({state: 'unavailable'});
      }
    }
    if (action === 'login') {
      const account = login.getElementById('userbh');
      const password = login.getElementById('pas1s');
      const form = account.form;
      if (!form || password.closest('form') !== form ||
          new URL(form.action, login.URL).origin !== origin) {
        return result({ok: false});
      }
      account.value = data.account;
      password.value = data.password;
      if (!form.xiyuanOriginalSubmit) form.xiyuanOriginalSubmit = form.submit.bind(form);
      form.submit = () => {
        // The portal uses form.submit(), which does not dispatch a submit event.
        // Remember which native values were actually sent, without storing them
        // in web storage or reading a password back from the page.
        try {
          sessionStorage.removeItem(loginStamp);
          if (data.stamp && account.value === data.account && password.value === data.password) {
            sessionStorage.setItem(loginStamp, data.stamp);
          }
        } catch (_) {}
        form.xiyuanOriginalSubmit();
      };
      login.getElementById('vcode').focus();
      return result({ok: true});
    }
    return result({page: 'login', rejected: !!text(login.getElementById('cw')?.value)});
  }

  function evaluationForms(doc) {
    const forms = [];
    const kind = pages.get(doc.location.pathname.toLowerCase());
    const term = doc.body?.innerText.match(/学期\s*[-：:>]*\s*(\d{4}\s*-\s*\d{4}\s*-\s*[12])/);
    const save = doc.getElementById('databc');
    const total = doc.getElementById('cpzf');
    const container = save?.form;
    if (!kind || !term || !container || !visible(save) || save.disabled ||
        label(save) !== '保存修改' || !visible(total) || total.form !== container ||
        new URL(container.action, doc.URL).origin !== origin) return forms;

    let target;
    let targetId;
    if (kind === 'counselor') {
      const select = doc.getElementById('fdyxm');
      const option = select?.selectedOptions[0];
      if (!visible(select) || select.form !== container || !option?.value) return forms;
      target = text(option.text);
      targetId = option.value;
    } else {
      const labels = Array.from(container.querySelectorAll('td')).filter((cell) =>
        visible(cell) && cell.children.length === 0 && /^班主任\s*[:：]/.test(text(cell.innerText)));
      if (labels.length !== 1) return forms;
      target = text(labels[0].innerText).replace(/^班主任\s*[:：]\s*/, '');
      targetId = target;
    }
    if (!target || /^(无|暂无|未设置|未分配|请选择)$/.test(target)) return forms;

    for (const table of doc.querySelectorAll('table')) {
      const rows = Array.from(table.rows).filter(visible);
      const header = rows.findIndex((row) => {
        const names = Array.from(row.cells).map((cell) => text(cell.innerText));
        return names[0] === '序号' && names[2] === '评分' &&
          names[1] === (kind === 'counselor' ? '测评要点' : '说明');
      });
      if (header < 0) continue;
      const fields = [];
      const criteria = [];
      let totalRow = false;
      for (const row of rows.slice(header + 1)) {
        const cells = Array.from(row.cells);
        const inputs = Array.from(row.querySelectorAll('input')).filter((el) =>
          visible(el) && !el.readOnly && !el.disabled && /^(text|number)$/.test(el.type));
        // 班主任表的合计行说明留空，cpzf 是两张表共同的只读总分字段。
        if (row.contains(total)) {
          totalRow = total.readOnly && inputs.length === 0;
          break;
        }
        const title = text(cells[1]?.innerText);
        const limit = title.match(/[（(]\s*(\d{1,3})\s*分\s*[）)]$/);
        const index = fields.length + 1;
        if (cells.length < 3 || +text(cells[0].innerText) !== index ||
            !limit || +limit[1] <= 0 || inputs.length !== 1 ||
            inputs[0].id !== 'cp' + index || inputs[0].form !== container) {
          break;
        }
        const field = inputs[0];
        const max = +limit[1];
        if (field.type === 'number' && (Number(field.min || 0) > 0 ||
            (field.max && Number(field.max) < max) || !['','1','any'].includes(field.step))) {
          break;
        }
        fields.push(field);
        const value = text(field.value);
        criteria.push({title, max, current: /^\d+$/.test(value) && +value <= max ? +value : null});
      }
      if (!totalRow || !criteria.length || criteria.reduce((sum, row) => sum + row.max, 0) > 1000) continue;
      const names = fields.map((field) => field.name || field.id);
      if (names.some((name) => !name) || new Set(names).size !== fields.length) continue;
      const signature = JSON.stringify([doc.location.pathname, term[1], kind, target,
        targetId, criteria.map((row, i) => [names[i], row.title, row.max])]);
      forms.push({signature, kind, term: term[1], target, criteria, fields, save, total});
    }
    return forms;
  }

  const forms = docs.flatMap(evaluationForms);
  const form = forms.length === 1 ? forms[0] : null;
  if (action === 'apply' || action === 'submit') {
    if (!form || form.signature !== data.signature ||
        form.criteria.length !== data.scores.length ||
        !data.scores.every((score, i) => Number.isInteger(score) &&
          score >= 0 && score <= form.criteria[i].max)) return result({ok: false});
    const matches = (candidate) => candidate?.signature === data.signature &&
      candidate.criteria.every((row, i) => row.current === data.scores[i]) &&
      /^\d+$/.test(text(candidate.total.value)) &&
      Number(candidate.total.value) === data.scores.reduce((sum, score) => sum + score, 0);
    if (action === 'apply') {
      form.fields.forEach((field, i) => { field.value = String(data.scores[i]); });
      for (const field of form.fields) {
        const Event = field.ownerDocument.defaultView.Event;
        field.dispatchEvent(new Event('input', {bubbles: true}));
        field.dispatchEvent(new Event('change', {bubbles: true}));
        field.dispatchEvent(new Event('blur'));
      }
      const updated = docs.flatMap(evaluationForms);
      return result({ok: updated.length === 1 && matches(updated[0])});
    }
    if (!matches(form)) return result({ok: false});
    // Yield so the platform WebView can relay any native website confirmation.
    setTimeout(() => {
      const updated = docs.flatMap(evaluationForms);
      if (updated.length === 1 && matches(updated[0])) updated[0].save.click();
    }, 0);
    return result({ok: true});
  }

  const links = types.map(([kind, , re]) => [kind, docs.flatMap(controls).find((el) =>
    el.matches('a') && re.test(label(el)))]);
  if (action === 'open') {
    const link = links.find(([kind]) => kind === data)?.[1];
    if (!link) return result({ok: false});
    setTimeout(() => link.click(), 0);
    return result({ok: true});
  }
  const next = docs.filter((doc) => pages.has(doc.location.pathname.toLowerCase()))
    .map((doc) => doc.querySelector('img[src="/imagesal/xyb.gif"][onclick="ckxyb()"]'))
    .filter(visible);
  if (action === 'next') {
    if (next.length !== 1) return result({ok: false});
    next[0].click();
    return result({ok: true});
  }
  if (form) {
    const {fields, save, total, ...snapshot} = form;
    return result({page: 'form', form: snapshot, authenticatedStamp: readStamp()});
  }
  if (links.some(([, link]) => !!link)) return result({page: 'menu', authenticatedStamp: readStamp()});
  const notice = next.length === 1;
  return result({page: notice ? 'notice' : 'unknown', authenticatedStamp: notice ? readStamp() : null});
})
''';
}
