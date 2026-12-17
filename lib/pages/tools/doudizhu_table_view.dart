part of 'doudizhu_page.dart';

// The felt and paper use their own palette so card suits remain distinguishable
// with either app theme.
const _dealDuration = Duration(milliseconds: 1400);
const _felt = Color(0xff153c38);
const _feltLight = Color(0xff296052);
const _paper = Color(0xfffffbef);
const _ink = Color(0xff202d32);
const _redSuit = Color(0xffab3543);
const _gold = Color(0xffffdc91);

class _GameTable extends StatelessWidget {
  const _GameTable(
      {required this.state,
      required this.selected,
      required this.controls,
      required this.dealing,
      required this.notice,
      required this.onHistory,
      required this.onSettings,
      required this.onLeave,
      required this.onRules,
      required this.clearSelection,
      required this.select});
  final DoudizhuState state;
  final Set<int> selected;
  final Widget controls;
  final bool dealing;
  final String? notice;
  final VoidCallback onSettings, onHistory, onLeave, onRules, clearSelection;
  final ValueChanged<Set<int>>? select;

  String get _status {
    final name =
        state.turn == null ? '' : state.players[state.turn!]?.name ?? '';
    return switch (state.phase) {
      DoudizhuPhase.bidding =>
        state.myTurn ? S.tr('轮到你叫分') : S.trArgs('等待 {name} 叫分', {'name': name}),
      DoudizhuPhase.playing => state.myTurn
          ? S.tr(state.trick.isEmpty ? '轮到你领出' : '轮到你出牌')
          : S.trArgs('等待 {name} 出牌', {'name': name}),
      DoudizhuPhase.finished =>
        S.tr(state.winner == state.landlord ? '地主获胜' : '农民获胜'),
      DoudizhuPhase.aborted =>
        S.tr(state.reason == 'left' ? '玩家离开，本局结束' : '重连超时，本局结束'),
      _ => '',
    };
  }

  static final _theme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
        seedColor: _gold,
        brightness: Brightness.dark,
        primary: _gold,
        onPrimary: _ink),
    visualDensity: VisualDensity.compact,
  );

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _theme,
      child: Scaffold(
        backgroundColor: _felt,
        body: DecoratedBox(
          decoration: const BoxDecoration(
              gradient: RadialGradient(
                  center: Alignment(0, -0.65),
                  radius: 1.45,
                  colors: [_feltLight, _felt])),
          child: SafeArea(child: LayoutBuilder(builder: (context, viewport) {
            // Multi-window and some tablets can ignore orientation requests.
            final portrait = viewport.maxHeight > viewport.maxWidth;
            final width = portrait ? viewport.maxHeight : viewport.maxWidth;
            final height = portrait ? viewport.maxWidth : viewport.maxHeight;
            return RotatedBox(
                quarterTurns: portrait ? 1 : 0,
                child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                        width: max(width, 570),
                        height: max(height, 290),
                        child: _layout(width, height))));
          })),
        ),
      ),
    );
  }

  Widget _layout(double width, double height) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(children: [
          _header(),
          Expanded(
              child: Stack(fit: StackFit.expand, children: [
            Row(children: [
              _opponent((state.you + 2) % 3, width),
              Expanded(child: _middle()),
              _opponent((state.you + 1) % 3, width),
            ]),
            if (dealing) _DealFlight(key: ValueKey(state.deal)),
          ])),
          SizedBox(height: 50, child: _fit(controls)),
          SizedBox(
              height: 22,
              child: Row(children: [
                Expanded(
                    child: _fit(
                        Text([
                          S.tr('我的手牌'),
                          if (state.landlord != null)
                            S.tr(state.landlord == state.you ? '地主' : '农民'),
                          selected.isEmpty
                              ? S.trArgs('剩 {n} 张', {'n': state.hand.length})
                              : S.trArgs('已选 {n} 张', {'n': selected.length}),
                        ].join(' · ')),
                        Alignment.centerLeft)),
                if (selected.isNotEmpty)
                  InkWell(
                      onTap: clearSelection,
                      child: Text(S.tr('清空选择'),
                          style: const TextStyle(color: _gold)))
                else if (select != null)
                  Text(S.tr('滑动选牌'),
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12)),
              ])),
          _Hand(
              key: ValueKey(state.deal),
              cards: state.hand.reversed.toList(growable: false),
              selected: selected,
              select: select,
              animate: dealing,
              cardWidth: (height * .21).clamp(52.0, 82.0)),
        ]),
      );

  Widget _header() => SizedBox(
      height: 42,
      child: Row(children: [
        BackButton(color: Colors.white, onPressed: onLeave),
        Expanded(
            child: _fit(
                Text(S.trArgs('底分 {bid} · ×{multiple}', {
                  'bid': state.bid > 0 ? state.bid : '—',
                  'multiple': state.multiplier,
                })),
                Alignment.centerLeft)),
        Text(S.tr('底牌'),
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(width: 6),
        for (var i = 0; i < 3; i++)
          Padding(
              padding: const EdgeInsets.only(left: 2),
              child: i < state.bottom.length
                  ? _Face(id: state.bottom[i], width: 23)
                  : const _CardBack(width: 23)),
        GameFeedback('ddz', inMatch: true, changed: onSettings),
        IconButton(
            onPressed: onHistory,
            tooltip: '本局出牌',
            icon: const Icon(Icons.history)),
        Expanded(
            child: Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                    onPressed: onRules,
                    tooltip: S.tr('玩法说明'),
                    icon: const Icon(Icons.help_outline_rounded)))),
      ]));

  Widget _opponent(int seat, double width) {
    final player = state.players[seat];
    final action = switch (player?.action) {
      'bid_1' => '叫 1 分',
      'bid_2' => '叫 2 分',
      'bid_3' => '叫 3 分',
      'no_bid' => '不叫',
      'pass' => '不出',
      _ => null,
    };
    final active = state.turn == seat;
    final score = state.scores?[seat];
    return SizedBox(
        width: width.clamp(570, 960) * 0.20,
        child: Align(
            child: _fit(Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.18),
                    borderRadius: AppTheme.radiusLgAll,
                    border: Border.all(color: active ? _gold : Colors.white24)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(
                      seat == state.landlord
                          ? Icons.star_rounded
                          : Icons.person_outline_rounded,
                      color: active ? _gold : Colors.white70,
                      size: 21),
                  Text(player?.name ?? S.tr('空座位'),
                      maxLines: 1,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                      [
                        if (state.landlord != null)
                          S.tr(seat == state.landlord ? '地主' : '农民'),
                        if (player != null && !player.online)
                          S.tr('暂离')
                        else
                          S.trArgs('剩 {n} 张', {'n': player?.remaining ?? 0}),
                      ].join(' · '),
                      style:
                          const TextStyle(fontSize: 12, color: Colors.white70)),
                  if (action != null && score == null)
                    Text(S.tr(action),
                        style: const TextStyle(color: _gold, fontSize: 12)),
                ])))));
  }

  Widget _middle() {
    final trick = DoudizhuRules.classify(state.trick);
    final scores = state.scores;
    return LayoutBuilder(
        builder: (context, box) => _fit(SizedBox(
            width: box.maxWidth,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(notice ?? (dealing ? S.tr('正在发牌') : _status),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700, color: _gold)),
              if (state.reason == 'redeal' &&
                  state.phase == DoudizhuPhase.bidding)
                Text(S.tr('三家未叫分，已重新发牌')),
              if (scores != null) ...[
                if (state.spring != null)
                  Text(S.tr(state.spring == 'spring' ? '春天' : '反春')),
                for (var i = 0; i < scores.length; i++)
                  Text(
                      '${state.players[i]?.name ?? S.tr('玩家')}  ${scores[i] > 0 ? '+' : ''}${scores[i]}',
                      style: TextStyle(
                          color: i == state.you ? _gold : Colors.white)),
              ] else if (trick != null && state.leader != null) ...[
                Text(
                    '${state.players[state.leader!]?.name ?? ''} · ${S.tr(trick.kind.label)}',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 4),
                _Hand(
                    cards: state.trick,
                    cardWidth: 36,
                    selected: const {},
                    animate: false),
              ],
            ]))));
  }
}

Widget _fit(Widget child, [Alignment alignment = Alignment.center]) =>
    FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child);

class _DealFlight extends StatelessWidget {
  const _DealFlight({super.key});
  @override
  Widget build(BuildContext context) {
    if ((MediaQuery.disableAnimationsOf(context) ||
        !GameFeedback.motion('ddz'))) {
      return const SizedBox.shrink();
    }
    const targets = [Alignment(-.78, 0), Alignment(.78, 0), Alignment(0, 1)];
    return IgnorePointer(
        child: ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: _dealDuration,
      builder: (context, progress, card) {
        if (progress == 1) return const SizedBox.shrink();
        // Four packets per seat. Stagger departures and ease each arrival;
        // the hand opens along the same timeline.
        const packets = 12;
        const flight = .21;
        final cards = <Widget>[];
        for (var i = 0; i < packets; i++) {
          final start = (1 - flight) * i / (packets - 1);
          final t = (progress - start) / flight;
          if (t <= 0 || t >= 1) continue;
          final eased = Curves.easeOutCubic.transform(t);
          cards.add(Align(
              alignment: Alignment.lerp(
                  const Alignment(0, -.92), targets[i % 3], eased)!,
              child: Opacity(
                  opacity: sin(t * pi),
                  child: Transform.rotate(
                      angle: (i % 3 - 1) * .12 * eased, child: card))));
        }
        return Stack(children: cards);
      },
      child: const _CardBack(width: 19),
    )));
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.width});
  final double width;
  @override
  Widget build(BuildContext context) => Container(
      width: width,
      height: width * 1.38,
      decoration: BoxDecoration(
          color: _felt,
          border: Border.all(color: Colors.white54),
          borderRadius: BorderRadius.circular(4)),
      alignment: Alignment.center,
      child: CustomPaint(
          size: Size.square(width * .48),
          painter: const _SuitPainter(3, _gold)));
}

// Draw the four suits directly. Some device fonts lack playing-card glyphs.
class _SuitPainter extends CustomPainter {
  const _SuitPainter(this.suit, this.color);
  final int suit;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width, size.height);
    final paint = Paint()..color = color;
    final path = Path();
    switch (suit) {
      case 0:
        path.moveTo(.5, .03);
        path.cubicTo(.45, .17, .05, .44, .05, .64);
        path.cubicTo(.05, .85, .32, .93, .49, .72);
        path.lineTo(.36, .98);
        path.lineTo(.64, .98);
        path.lineTo(.51, .72);
        path.cubicTo(.68, .93, .95, .85, .95, .64);
        path.cubicTo(.95, .44, .55, .17, .5, .03);
      case 1:
        path.moveTo(.5, .94);
        path.cubicTo(.41, .83, .04, .58, .04, .32);
        path.cubicTo(.04, .05, .34, -.03, .50, .21);
        path.cubicTo(.66, -.03, .96, .05, .96, .32);
        path.cubicTo(.96, .58, .59, .83, .5, .94);
      case 2:
        for (final center in const [
          Offset(.50, .28),
          Offset(.28, .59),
          Offset(.72, .59)
        ]) {
          canvas.drawCircle(center, .24, paint);
        }
        path.moveTo(.5, .42);
        path.lineTo(.65, .97);
        path.lineTo(.35, .97);
      case 3:
        path.moveTo(.50, .02);
        path.lineTo(.94, .50);
        path.lineTo(.50, .98);
        path.lineTo(.06, .50);
    }
    canvas.drawPath(path..close(), paint);
  }

  @override
  bool shouldRepaint(_SuitPainter old) =>
      old.suit != suit || old.color != color;
}

class _Face extends StatelessWidget {
  const _Face(
      {required this.id,
      required this.width,
      this.selected = false,
      this.exposed});
  final int id;
  final double width;
  final double? exposed;
  final bool selected;

  Widget _symbol(double size, Color color) => id >= 52
      ? Icon(Icons.star_rounded, size: size, color: color)
      : CustomPaint(
          size: Size.square(size), painter: _SuitPainter(id % 4, color));

  @override
  Widget build(BuildContext context) {
    final joker = id >= 52;
    final rank = DoudizhuRules.ranks[DoudizhuRules.rankOf(id)];
    final color = id.isOdd ? _redSuit : _ink;
    final visible = max(1.0, (exposed ?? width) - width * .07 - 2);
    final label = joker
        ? (S.tr(rank) == rank ? rank.substring(0, 1) : (id == 52 ? 'SJ' : 'BJ'))
        : rank;
    return Container(
        width: width,
        height: width * 1.38,
        padding: EdgeInsets.only(left: width * .07, top: 2),
        decoration: BoxDecoration(
            color: selected ? _gold : _paper,
            borderRadius: BorderRadius.circular(width * .11),
            border: Border.all(color: const Color(0xffb6b6a4))),
        child: Stack(children: [
          Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: _symbol(width * .56, color.withValues(alpha: .16)))),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: visible,
                height: width * .39,
                child: _fit(
                    Text(label,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                            color: color,
                            fontSize: width * .36,
                            height: 1.03,
                            fontWeight: FontWeight.w800)),
                    Alignment.centerLeft)),
            _symbol(min(visible, width * .24), color),
          ]),
        ]));
  }
}

class _Hand extends StatefulWidget {
  const _Hand(
      {super.key,
      required this.cards,
      required this.cardWidth,
      required this.selected,
      required this.animate,
      this.select});
  final List<int> cards;
  final double cardWidth;
  final Set<int> selected;
  final bool animate;
  final ValueChanged<Set<int>>? select;
  @override
  State<_Hand> createState() => _HandState();
}

class _HandState extends State<_Hand> with SingleTickerProviderStateMixin {
  late final _deal = AnimationController(vsync: this, duration: _dealDuration);
  int? _anchor;
  Set<int> _beforeDrag = const {};
  int? _lastIndex;
  bool _addRange = true;

  @override
  void didUpdateWidget(_Hand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate && !widget.animate) _deal.value = 1;
    if (widget.select == null || !listEquals(widget.cards, oldWidget.cards)) {
      _endDrag();
    }
  }

  void _endDrag() {
    _anchor = null;
    _lastIndex = null;
    _beforeDrag = const {};
  }

  void _paintRange(int index) {
    final anchor = _anchor;
    if (anchor == null || _lastIndex == index) return;
    _lastIndex = index;
    final next = {..._beforeDrag};
    final slice =
        widget.cards.getRange(min(index, anchor), max(index, anchor) + 1);
    if (_addRange) {
      next.addAll(slice);
    } else {
      next.removeAll(slice);
    }
    widget.select?.call(next);
  }

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _deal.forward();
    } else {
      _deal.value = 1;
    }
  }

  @override
  void dispose() {
    _deal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = widget.cardWidth;
    final lift = width > 40 ? 10.0 : 0.0;
    return SizedBox(
        height: width * 1.38 + lift + 2,
        child: LayoutBuilder(builder: (context, box) {
          final step = widget.cards.length <= 1
              ? 0.0
              : min(width * .68,
                  (box.maxWidth - width) / (widget.cards.length - 1));
          final left =
              (box.maxWidth - width - step * (widget.cards.length - 1)) / 2;
          final reduced = (MediaQuery.disableAnimationsOf(context) ||
              !GameFeedback.motion('ddz'));
          final stack = AnimatedBuilder(
            animation: _deal,
            builder: (context, _) => Stack(children: [
              for (var i = 0; i < widget.cards.length; i++)
                _card(i, width, step, left, lift, reduced ? 1 : _deal.value),
            ]),
          );
          if (widget.select == null || widget.cards.isEmpty) return stack;
          int indexAt(double x) => step == 0
              ? 0
              : ((x - left) / step).floor().clamp(0, widget.cards.length - 1);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (details) {
              final x = details.localPosition.dx;
              if (x < left ||
                  x > left + step * (widget.cards.length - 1) + width) {
                return;
              }
              _anchor = indexAt(x);
              _beforeDrag = {...widget.selected};
              _addRange = !_beforeDrag.contains(widget.cards[_anchor!]);
              _paintRange(_anchor!);
            },
            onHorizontalDragUpdate: (details) =>
                _paintRange(indexAt(details.localPosition.dx)),
            onHorizontalDragEnd: (_) => _endDrag(),
            onHorizontalDragCancel: () {
              if (_anchor != null) widget.select?.call({..._beforeDrag});
              _endDrag();
            },
            child: stack,
          );
        }));
  }

  Widget _card(int index, double width, double step, double left, double lift,
      double progress) {
    final id = widget.cards[index];
    final t = Curves.easeOut.transform(
        ((progress - .78 * index / max(1, widget.cards.length - 1)) / .22)
            .clamp(0.0, 1.0));
    final raised = widget.selected.contains(id);
    final tap = widget.select;
    return Positioned(
        key: ValueKey(id),
        left: left +
            step * index +
            (1 - t) * step * (widget.cards.length / 2 - index),
        top: lift - (1 - t) * width,
        child: AnimatedSlide(
            offset: Offset(0, raised ? -lift / (width * 1.38) : 0),
            duration: (MediaQuery.disableAnimationsOf(context) ||
                    !GameFeedback.motion('ddz'))
                ? Duration.zero
                : const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: Opacity(
                opacity: t,
                child: Semantics(
                    button: tap != null,
                    selected: raised,
                    label:
                        '${S.tr(DoudizhuRules.ranks[DoudizhuRules.rankOf(id)])}${id >= 52 ? '' : DoudizhuRules.suits[id % 4]}',
                    child: GestureDetector(
                        onTap: tap == null
                            ? null
                            : () {
                                final next = {...widget.selected};
                                if (!next.remove(id)) next.add(id);
                                tap(next);
                              },
                        child: ExcludeSemantics(
                            child: _Face(
                                id: id,
                                width: width,
                                selected: raised,
                                exposed: index + 1 == widget.cards.length
                                    ? width
                                    : step)))))));
  }
}
