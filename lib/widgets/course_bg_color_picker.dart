import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import 'course_background.dart';
import 'entry_dialog.dart';

/// 课表底色与双色渐变。拖动即时预览，松手后提交。颜色代码只更换 RGB，保留透明度。
class CourseBgColorPicker extends StatefulWidget {
  const CourseBgColorPicker({
    super.key,
    required this.initial,
    this.end,
    this.onEndChanged,
    this.onPair,
    this.gradientStyle = 'vertical',
    required this.onChanged,
    this.onColorCommitted,
    this.gradient = false,
    this.gradientStrength = 0.78,
    this.onGradientStrengthChanged,
    this.onGradientStrengthCommitted,
  });

  /// 当前颜色（ARGB），null = 未设置。
  final int? initial;
  final int? end;
  final ValueChanged<int>? onEndChanged;
  final void Function(int start, int? end, bool gradient, bool reset)? onPair;
  final String gradientStyle;

  final ValueChanged<int> onChanged;
  final VoidCallback? onColorCommitted;

  /// 是否按所选样式绘制背景渐变。
  final bool gradient;

  /// 渐变强度（0~1）。
  final double gradientStrength;
  final ValueChanged<double>? onGradientStrengthChanged;
  final VoidCallback? onGradientStrengthCommitted;

  @override
  State<CourseBgColorPicker> createState() => _CourseBgColorPickerState();
}

class _CourseBgColorPickerState extends State<CourseBgColorPicker> {
  late HSVColor _hsv;
  late double _alpha;

  bool _editingEnd = false;
  bool get _pair => widget.gradient && widget.end != null;
  int get _start => widget.initial ?? CourseStorage.mistTop;
  int get _current => _editingEnd && _pair ? widget.end! : _start;
  static const _pairs = [
    ('晴空', CourseStorage.skyTop, CourseStorage.skyBottom),
    ('雾蓝', CourseStorage.mistTop, CourseStorage.mistBottom),
    ('樱雪', 0xFFFFF0F2, 0xFFE7D8F4),
    ('青瓷', 0xFFEAF8F5, 0xFFB7DEDA),
    ('奶杏', 0xFFFFF7E9, 0xFFF5D5BD),
    ('暮色', 0xFF283351, 0xFF101827),
  ];

  @override
  void initState() {
    super.initState();
    _readColor();
  }

  @override
  void didUpdateWidget(covariant CourseBgColorPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = _editingEnd ? oldWidget.end : oldWidget.initial;
    if (!_pair) _editingEnd = false;
    if (previous != _current &&
        _current != _hsv.withAlpha(_alpha).toColor().toARGB32()) {
      _readColor();
    }
  }

  void _readColor() {
    final color = Color(_current);
    _hsv = HSVColor.fromColor(color);
    _alpha = color.a.clamp(0.1, 1.0);
  }

  void _emit() {
    final c = _hsv.withAlpha(_alpha).toColor();
    if (_editingEnd && _pair) {
      widget.onEndChanged?.call(c.toARGB32());
    } else {
      widget.onChanged(c.toARGB32());
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = _hsv.withAlpha(_alpha).toColor();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.onPair != null) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final pair in _pairs) Expanded(child: _pairTile(pair)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final kind in ['纯色', '同色渐变', '双色渐变'])
              ChoiceChip(
                label: Text(S.tr(kind),
                    style: const TextStyle(fontSize: AppTheme.fontSmall)),
                selected: kind ==
                    (!widget.gradient
                        ? '纯色'
                        : _pair
                            ? '双色渐变'
                            : '同色渐变'),
                onSelected: (_) {
                  widget.onPair!(
                      _start,
                      kind == '双色渐变'
                          ? (widget.end ?? CourseStorage.mistBottom)
                          : null,
                      kind != '纯色',
                      false);
                },
              ),
          ]),
          const SizedBox(height: 10),
          if (_pair)
            Row(children: [
              Expanded(child: _endpoint(false)),
              IconButton(
                tooltip: S.tr('交换两色'),
                icon: const Icon(Icons.swap_horiz_rounded),
                onPressed: () =>
                    widget.onPair!(widget.end!, _start, true, false),
              ),
              Expanded(child: _endpoint(true)),
            ]),
        ],
        Row(children: [
          Expanded(
              child: Text(S.tr(_pair ? (_editingEnd ? '结束色' : '起始色') : '底色'),
                  style: TextStyle(
                      color: context.textSecondary,
                      fontSize: AppTheme.fontSmall))),
          TextButton.icon(
            key: const ValueKey('course-color-code'),
            onPressed: _editCode,
            icon: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: context.borderColor),
                    color: cur)),
            label: Text('#${_hex(cur)}',
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: context.actionColor,
                    fontSize: AppTheme.fontBody)),
          ),
        ]),
        _label(context, '色相', '${_hsv.hue.round()}°'),
        const SizedBox(height: 6),
        _GradientBar(
          gradient: const LinearGradient(colors: [
            Color(0xFFFF0000),
            Color(0xFFFFFF00),
            Color(0xFF00FF00),
            Color(0xFF00FFFF),
            Color(0xFF0000FF),
            Color(0xFFFF00FF),
            Color(0xFFFF0000),
          ]),
          value: _hsv.hue / 360,
          thumbColor: cur,
          onChanged: (v) {
            setState(() => _hsv = _hsv.withHue(v * 360));
            _emit();
          },
          onChangeEnd: widget.onColorCommitted,
        ),
        const SizedBox(height: 12),

        // 饱和度
        _label(context, '饱和度', '${(_hsv.saturation * 100).round()}%'),
        const SizedBox(height: 6),
        _GradientBar(
          gradient: LinearGradient(colors: [
            HSVColor.fromAHSV(1, _hsv.hue, 0, _hsv.value).toColor(),
            HSVColor.fromAHSV(1, _hsv.hue, 1, _hsv.value).toColor(),
          ]),
          value: _hsv.saturation,
          thumbColor: cur,
          onChanged: (v) {
            setState(() => _hsv = _hsv.withSaturation(v));
            _emit();
          },
          onChangeEnd: widget.onColorCommitted,
        ),
        const SizedBox(height: 12),

        // 透明度
        _label(context, '明度', '${(_hsv.value * 100).round()}%'),
        _GradientBar(
          gradient: LinearGradient(
              colors: [Colors.black, _hsv.withAlpha(1).withValue(1).toColor()]),
          value: _hsv.value,
          thumbColor: cur,
          onChanged: (v) {
            setState(() => _hsv = _hsv.withValue(v));
            _emit();
          },
          onChangeEnd: widget.onColorCommitted,
        ),
        const SizedBox(height: 8),
        _label(context, '不透明度', '${(_alpha * 100).round()}%'),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: SliderComponentShape.noOverlay,
          ),
          child: Slider(
            value: _alpha,
            min: 0.1,
            max: 1.0,
            // 用**不透明**版本做轨道色：半透明时拉到 10% 轨道几乎看不见，
            // 看起来就像「没有这个滑杆」（2026-10-26 反馈）
            activeColor: context.actionColor,
            inactiveColor: context.borderColor,
            onChanged: (v) {
              setState(() => _alpha = v);
              _emit();
            },
            onChangeEnd: (_) => widget.onColorCommitted?.call(),
          ),
        ),

        // 渐变强度：开关打开时才给滑杆
        if (widget.gradient) ...[
          Row(
            children: [
              Expanded(
                  child: Text(S.tr('渐变强度'),
                      style: TextStyle(
                          fontSize: AppTheme.fontSmall,
                          color: context.textSecondary))),
              Text('${(widget.gradientStrength * 100).round()}%',
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textTertiary)),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: SliderComponentShape.noOverlay,
            ),
            child: Slider(
              value: widget.gradientStrength.clamp(0.0, 1.0),
              min: 0,
              max: 1,
              activeColor: context.actionColor,
              inactiveColor: context.borderColor,
              onChanged: widget.onGradientStrengthChanged,
              onChangeEnd: (_) => widget.onGradientStrengthCommitted?.call(),
            ),
          ),
        ],
      ],
    );
  }

  Widget _label(BuildContext context, String a, String b) => Row(
        children: [
          Expanded(
              child: Text(S.tr(a),
                  style: TextStyle(
                      fontSize: AppTheme.fontSmall,
                      color: context.textSecondary))),
          Text(b,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall, color: context.textTertiary)),
        ],
      );

  String _hex(Color c) =>
      (c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase();

  Widget _endpoint(bool end) {
    final selected = end == _editingEnd;
    final color = Color(end ? widget.end! : _start);
    return Semantics(
      button: true,
      selected: selected,
      label: S.tr(end ? '结束色' : '起始色'),
      child: InkWell(
        onTap: () => setState(() {
          _editingEnd = end;
          _readColor();
        }),
        borderRadius: AppTheme.radiusSmAll,
        child: Container(
            height: 42,
            decoration: BoxDecoration(
                color: color,
                borderRadius: AppTheme.radiusSmAll,
                border: Border.all(
                    width: selected ? 2 : 1,
                    color:
                        selected ? context.actionColor : context.borderColor)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(S.tr(end ? '结束色' : '起始色'),
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.foregroundOn(
                            Color.alphaBlend(color, context.surfaceColor)))))),
      ),
    );
  }

  Widget _pairTile((String, int, int) pair) {
    final (name, first, last) = pair;
    final selected = _pair &&
        first == _start &&
        last == widget.end &&
        widget.gradientStyle == 'vertical' &&
        widget.gradientStrength == 1;
    return Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          borderRadius: AppTheme.radiusSmAll,
          onTap: () {
            setState(() {
              _editingEnd = false;
              _readColor();
            });
            widget.onPair!(first, last, true, true);
          },
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              child: Column(children: [
                Container(
                    height: 42,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                        border: Border.all(
                            width: selected ? 2 : 1,
                            color: selected
                                ? context.actionColor
                                : context.borderColor),
                        borderRadius: AppTheme.radiusSmAll),
                    child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: CourseColorCanvas(
                            color: Color(first),
                            endColor: Color(last),
                            strength: 1,
                            style: 'vertical',
                            child: const SizedBox.expand()))),
                const SizedBox(height: 4),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(S.tr(name),
                        style: TextStyle(
                            color: selected
                                ? context.actionColor
                                : context.textSecondary,
                            fontWeight:
                                selected ? FontWeight.bold : FontWeight.normal,
                            fontSize: AppTheme.fontSmall)))
              ])),
        ));
  }

  Future<void> _editCode() async {
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => _CourseHexDialog(code: _hex(_hsv.toColor())),
    );
    if (value == null || !mounted) return;
    setState(() => _hsv = HSVColor.fromColor(Color(value)));
    _emit();
    widget.onColorCommitted?.call();
  }
}

class _CourseHexDialog extends StatefulWidget {
  const _CourseHexDialog({required this.code});
  final String code;
  @override
  State<_CourseHexDialog> createState() => _CourseHexDialogState();
}

class _CourseHexDialogState extends State<_CourseHexDialog> {
  late final _controller = TextEditingController(text: widget.code)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.code.length);
  String? _error;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _apply() {
    final digits = _controller.text.trim().replaceFirst(RegExp(r'^#'), '');
    final color = int.tryParse(digits, radix: 16);
    if (digits.length != 6 || color == null) {
      setState(() => _error = S.tr('请输入六位颜色代码'));
      return;
    }
    Navigator.pop(context, 0xff000000 | color);
  }

  @override
  Widget build(BuildContext context) => EntryDialog(
        title: S.tr('颜色代码'),
        action: S.tr('应用'),
        onSave: _apply,
        error: _error,
        pinActionAboveKeyboard: true,
        children: [
          TextField(
            autofocus: true,
            controller: _controller,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-F]'))
            ],
            onSubmitted: (_) => _apply(),
            decoration:
                EntryDialog.field(context, '#E8E8F4', icon: Icons.tag_rounded),
          )
        ],
      );
}

/// 可拖动的渐变取色条（色相 / 饱和度共用）。
class _GradientBar extends StatelessWidget {
  const _GradientBar({
    required this.gradient,
    required this.value,
    required this.thumbColor,
    required this.onChanged,
    this.onChangeEnd,
  });

  final Gradient gradient;
  final double value; // 0~1
  final Color thumbColor;
  final ValueChanged<double> onChanged;
  final VoidCallback? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        void handle(Offset p) => onChanged((p.dx / w).clamp(0.0, 1.0));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => handle(d.localPosition),
          onHorizontalDragUpdate: (d) => handle(d.localPosition),
          onHorizontalDragEnd: (_) => onChangeEnd?.call(),
          onHorizontalDragCancel: onChangeEnd,
          onTapUp: (details) {
            handle(details.localPosition);
            onChangeEnd?.call();
          },
          child: SizedBox(
            height: 26,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 10,
                  decoration: BoxDecoration(
                    gradient: gradient,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: context.borderColor),
                  ),
                ),
                Positioned(
                  left: (w - 16) * value,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: thumbColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x22000000),
                            blurRadius: 3,
                            offset: Offset(0, 1)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
