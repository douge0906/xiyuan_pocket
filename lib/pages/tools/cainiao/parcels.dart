part of '../cainiao_page.dart';

String _searchKey(String value) =>
    value.replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();

extension _ParcelList on _CainiaoPageState {
  String _updatedLabel(DateTime at) {
    String pad(int n) => n.toString().padLeft(2, '0');
    final hm = '${pad(at.hour)}:${pad(at.minute)}';
    final time = DateUtils.isSameDay(at, DateTime.now())
        ? hm
        : '${at.year}-${pad(at.month)}-${pad(at.day)} $hm';
    return S.trArgs(_cached ? '正在显示缓存 · {t}' : '上次更新 · {t}', {'t': time});
  }

  void _clearSearch() {
    _searchController.clear();
    _setQuery('');
    FocusScope.of(context).unfocus();
  }

  Widget _buildParcels(BuildContext context) {
    if (_loading && _stations.isEmpty) {
      return const LoadingState(rows: 4);
    }
    if (_needActivate) {
      return EmptyState(
        artVariant: EmptyArtVariant.parcel,
        message: S.tr('还需激活菜鸟驿站'),
        hint: S.tr('请先到手机淘宝「菜鸟驿站」里激活取件，再回来刷新。'),
        action: FilledButton(
            onPressed: _loadPackages, child: Text(S.tr('我已激活，刷新'))),
      );
    }
    if (_error != null && _stations.isEmpty) {
      return ErrorState(message: S.tr(_error!), onRetry: _loadPackages);
    }
    final groups = <CainiaoStation, List<CainiaoParcel>>{};
    final picked = <CainiaoParcel>[];
    final keyword = _searchKey(_query);
    final searching = keyword.isNotEmpty;
    bool matches(String value) => _searchKey(value).contains(keyword);
    int count = 0;
    for (final station in _stations) {
      final all =
          !searching || matches(station.name) || matches(station.address);
      for (final parcel in station.parcels) {
        if (_removed.contains(parcel.normalizedWaybill)) continue;
        if (!all &&
            !matches(parcel.waybillNo) &&
            !matches(cainiaoCarrierName(parcel.carrier)) &&
            !matches(parcel.carrier) &&
            !(parcel.hasPickupCode && matches(parcel.pickupCode))) {
          continue;
        }
        if (parcel.picked) {
          picked.add(parcel);
        } else {
          groups.putIfAbsent(station, () => []).add(parcel);
          count++;
        }
      }
    }
    final t = context.tokens;
    final compact = t.isAiry &&
        (MediaQuery.sizeOf(context).width < 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 16);
    final empty = groups.isEmpty && picked.isEmpty;
    final allDone =
        !searching && count == 0 && (picked.isNotEmpty || _removed.isNotEmpty);
    return RefreshIndicator(
      onRefresh: _loadPackages,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (searching || empty)
            const SizedBox.shrink()
          else
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.fromLTRB(18, 6, 10, 6),
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: t.isAiry
                          ? [t.heroFill, t.heroGlow]
                          : [
                              Color.alphaBlend(
                                  const Color(0x26794CFF), context.cardColor),
                              Color.alphaBlend(
                                  const Color(0x14EE8AFC), context.cardColor),
                            ]),
                  borderRadius: AppTheme.radiusLgAll),
              child: Row(children: [
                Expanded(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        allDone
                            ? S.tr('包裹都取完啦')
                            : S.trArgs(compact ? '待取 {n} 件' : '有 {n} 件包裹待取',
                                {'n': count}),
                        style: TextStyle(
                            fontSize: AppTheme.fontHeading,
                            fontWeight: FontWeight.w800,
                            color: context.textPrimary)),
                    if (_fetchedAt != null) ...[
                      const SizedBox(height: 5),
                      _updateTime(context),
                    ],
                  ],
                )),
                DeerArt(allDone ? EmptyArtVariant.done : EmptyArtVariant.parcel,
                    size: compact ? 64 : 78, scenery: false),
              ]),
            ),
          if (searching || !empty || _query.isNotEmpty)
            _buildSearchBar(context),
          if (_fetchedAt != null && (searching || empty)) _updateTime(context),
          if (_error != null) _message(context, _error!, true),
          if (_notice != null) _message(context, _notice!, _noticeWarn),
          if (empty)
            EmptyState(
              artVariant: searching
                  ? EmptyArtVariant.search
                  : allDone
                      ? EmptyArtVariant.done
                      : EmptyArtVariant.parcel,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
              message: S.tr(searching
                  ? '没有匹配的包裹'
                  : allDone
                      ? '包裹都取完啦'
                      : '暂时没有待取包裹'),
              hint:
                  S.tr(searching ? '换个取件码、运单号、驿站或快递公司试试' : '有新包裹到站时，下拉刷新即可看到。'),
              action: OutlinedButton(
                onPressed: searching ? _clearSearch : _loadPackages,
                child: Text(S.tr(searching ? '清除搜索' : '刷新')),
              ),
            ),
          for (final group in groups.entries) ...[
            _StationTitle(station: group.key),
            for (final item in group.value)
              _ParcelCard(
                key: ObjectKey(item),
                parcel: item,
                resolving: _resolving.contains(item.normalizedWaybill),
                onCopy: () => _copyCode(item),
                onCopyWaybill: item.waybillNo.trim().isEmpty
                    ? null
                    : () => _copyWaybill(item),
                onResolve:
                    !item.hasPickupCode && item.normalizedWaybill.isNotEmpty
                        ? () => _resolveCode(item)
                        : null,
                onPicked: item.normalizedWaybill.isEmpty
                    ? null
                    : () => _markPicked(item),
              ),
          ],
          if (picked.isNotEmpty) ...[
            const SizedBox(height: 6),
            _SectionTitle(
              title: S.trArgs('已取 {n} 件', {'n': picked.length}),
            ),
            for (final item in picked)
              _PickedRow(
                parcel: item,
                onRemove: item.normalizedWaybill.isEmpty
                    ? null
                    : () => _markPicked(item),
              ),
          ],
          if (_removed.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: _restoreRemoved,
                child: Text(S.trArgs('恢复已移除的 {n} 件', {'n': _removed.length})),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            S.tr('淘宝登录态仅保存在本机'),
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: AppTheme.fontCaption, color: context.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _updateTime(BuildContext context) {
    final at = _fetchedAt!;
    final stale =
        _cached && DateTime.now().difference(at) > CainiaoStore.packagesTtl;
    return Text(_updatedLabel(at),
        style: TextStyle(
            fontSize: AppTheme.fontSmall,
            color: stale ? context.warningColor : context.textSecondary));
  }

  Widget _message(BuildContext context, String message, bool warning) {
    final color = warning ? context.warningColor : context.textSecondary;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(
              warning
                  ? Icons.info_outline_rounded
                  : Icons.hourglass_top_rounded,
              size: 17,
              color: color),
          const SizedBox(width: 6),
          Expanded(
              child: Text(S.tr(message),
                  style:
                      TextStyle(fontSize: AppTheme.fontSmall, color: color))),
        ]));
  }

  Widget _buildSearchBar(BuildContext context) {
    final t = context.tokens;
    final compact = MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 16;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _searchController,
        onChanged: _setQuery,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.search,
        style:
            TextStyle(fontSize: AppTheme.fontBody, color: context.textPrimary),
        decoration: InputDecoration(
          isDense: false,
          hintText: S.tr(compact ? '搜索包裹' : '搜取件码、运单号、驿站或快递公司'),
          hintStyle: TextStyle(
              fontSize: AppTheme.fontBody, color: context.textTertiary),
          prefixIcon:
              Icon(Icons.search_rounded, size: 20, color: context.textTertiary),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: S.tr('清除'),
                  onPressed: _clearSearch,
                  icon: Icon(Icons.close_rounded,
                      size: 18, color: context.textTertiary),
                ),
          filled: true,
          fillColor: context.cardColor,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: AppTheme.radiusMdAll,
            borderSide: t.isAiry
                ? BorderSide.none
                : BorderSide(color: context.borderColor),
          ),
          focusedBorder: t.isAiry
              ? OutlineInputBorder(
                  borderRadius: AppTheme.radiusMdAll,
                  borderSide: BorderSide(color: t.actionInk),
                )
              : null,
          enabledBorder: OutlineInputBorder(
            borderRadius: AppTheme.radiusMdAll,
            borderSide: t.isAiry
                ? BorderSide.none
                : BorderSide(color: context.borderColor),
          ),
        ),
      ),
    );
  }
}

class _StationTitle extends StatelessWidget {
  const _StationTitle({required this.station});
  final CainiaoStation station;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.place_outlined, size: 20, color: context.actionColor),
        const SizedBox(width: 6),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(station.name.isEmpty ? S.tr('菜鸟驿站') : station.name,
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppTheme.fontBody,
                  color: context.textPrimary)),
          if (station.address.isNotEmpty &&
              station.address != station.name) ...[
            const SizedBox(height: 3),
            Text(station.address,
                style: TextStyle(
                    color: context.textSecondary,
                    fontSize: AppTheme.fontSmall)),
          ],
        ])),
      ]),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(title,
          style: TextStyle(
              fontSize: AppTheme.fontBody,
              fontWeight: FontWeight.w700,
              color: context.textPrimary)),
    );
  }
}

class _ParcelCard extends StatelessWidget {
  const _ParcelCard({
    super.key,
    required this.parcel,
    required this.resolving,
    required this.onCopy,
    required this.onCopyWaybill,
    this.onResolve,
    this.onPicked,
  });

  final CainiaoParcel parcel;
  final bool resolving;
  final VoidCallback onCopy;
  final VoidCallback? onCopyWaybill;
  final VoidCallback? onResolve;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final carrier = cainiaoCarrierName(parcel.carrier);
    final imageUrl = (parcel.imageUrl ?? '').trim();
    final arrived = parcel.arrivedLabel;
    final compact = MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 17;
    return AppCard(
      radius: AppTheme.radiusLg,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(carrier.isEmpty ? S.tr('包裹') : carrier,
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: AppTheme.fontBody,
                              color: context.textPrimary)),
                      if (arrived.isNotEmpty || parcel.tailLabel.isNotEmpty)
                        Text(
                            arrived.isNotEmpty
                                ? S.trArgs('{t} 到站', {'t': arrived})
                                : S.trArgs('尾号 {t}', {'t': parcel.tailLabel}),
                            style: TextStyle(
                                fontSize: AppTheme.fontSmall,
                                color: context.textSecondary)),
                    ]),
                const SizedBox(height: 3),
                if (parcel.hasPickupCode)
                  Semantics(
                      button: true,
                      label: S.tr('取件码 · 轻点复制'),
                      child: InkWell(
                        onTap: onCopy,
                        borderRadius: AppTheme.radiusSmAll,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Flexible(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(parcel.pickupCode,
                                        style: TextStyle(
                                            fontSize: 28,
                                            letterSpacing: 1.2,
                                            fontFeatures: context.tokens.isAiry
                                                ? const [
                                                    FontFeature.tabularFigures()
                                                  ]
                                                : null,
                                            fontWeight: FontWeight.w800,
                                            color: context.actionColor)))),
                            const SizedBox(width: 10),
                            Icon(Icons.copy_rounded,
                                size: 17, color: context.actionColor),
                            const SizedBox(width: 6),
                          ]),
                        ),
                      ))
                else
                  InkWell(
                      onTap: resolving ? null : onResolve,
                      borderRadius: AppTheme.radiusSmAll,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(children: [
                          if (resolving)
                            const SizedBox.square(
                                dimension: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                          else
                            Icon(Icons.lock_clock_outlined,
                                size: 18, color: context.textSecondary),
                          const SizedBox(width: 6),
                          Expanded(
                              child: Text(
                                  S.tr(resolving
                                      ? '正在补全取件码…'
                                      : onResolve == null
                                          ? '暂未取得取件码'
                                          : '码已隐藏，点按补全'),
                                  style: TextStyle(
                                      fontSize: AppTheme.fontBody,
                                      fontWeight: FontWeight.w600,
                                      color: context.actionColor))),
                        ]),
                      )),
              ],
            )),
            if (imageUrl.isNotEmpty) ...[
              const SizedBox(width: 10),
              _ParcelThumb(
                  key: ValueKey(imageUrl),
                  url: imageUrl,
                  size: compact ? 58 : 76),
            ],
          ]),
          const SizedBox(height: 6),
          Divider(height: 1, color: context.borderColor),
          _footer(context),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final waybill = InkWell(
        onTap: onCopyWaybill,
        borderRadius: AppTheme.radiusSmAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: Text(parcel.waybillNo,
                    style: TextStyle(
                        fontSize: AppTheme.fontSmall,
                        color: context.textSecondary))),
            if (onCopyWaybill != null) ...[
              const SizedBox(width: 5),
              Icon(Icons.copy_outlined, size: 14, color: context.textSecondary),
            ],
          ]),
        ));
    final picked = Tooltip(
        message: S.tr('标记已取件'),
        child: TextButton.icon(
          icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
          onPressed: onPicked,
          style: TextButton.styleFrom(
            foregroundColor: context.actionColor,
            backgroundColor: context.actionColor.withValues(alpha: .06),
            minimumSize: const Size(44, 36),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          label: Text(S.tr('标记已取'),
              style: const TextStyle(
                  fontSize: AppTheme.fontSmall, fontWeight: FontWeight.w600)),
        ));
    if (context.tokens.isAiry) {
      // 以实际字宽决定是否另起一行，避免运单号和已取按钮互相挤压。
      return OverflowBar(
        spacing: 8,
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.end,
        children: [
          if (parcel.waybillNo.isNotEmpty)
            Tooltip(
                message: onCopyWaybill == null ? '' : S.tr('复制运单号'),
                child: waybill),
          if (onPicked != null) picked,
        ],
      );
    }
    return Row(children: [
      Expanded(child: waybill),
      if (onPicked != null) ...[const SizedBox(width: 8), picked],
    ]);
  }
}

/// 只有图片地址变化时才重新加载，搜索、补码等重建不会重复请求。
class _ParcelThumb extends StatefulWidget {
  const _ParcelThumb({super.key, required this.url, required this.size});
  final String url;
  final double size;

  @override
  State<_ParcelThumb> createState() => _ParcelThumbState();
}

class _ParcelThumbState extends State<_ParcelThumb> {
  late final _bytes = CainiaoPhoto.load(widget.url);

  @override
  Widget build(BuildContext context) {
    const fallback = DeerArt(EmptyArtVariant.parcel, size: 52, scenery: false);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: widget.size,
        height: widget.size,
        color: context.borderColor.withValues(alpha: .35),
        child: FutureBuilder<Uint8List?>(
          future: _bytes,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return snapshot.connectionState == ConnectionState.waiting
                  ? const Center(
                      child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2)))
                  : const Center(child: fallback);
            }
            return Image.memory(
              data,
              fit: BoxFit.cover,
              cacheWidth: 192,
              errorBuilder: (_, __, ___) => const Center(child: fallback),
              frameBuilder: (context, child, frame, _) {
                if (frame == null) return child;
                return Semantics(
                  button: true,
                  label: S.tr('放大入库照片'),
                  child: GestureDetector(
                    onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => _ParcelPhoto(bytes: data)),
                    child: Stack(fit: StackFit.expand, children: [
                      child,
                      const Positioned(
                          right: 3,
                          bottom: 3,
                          child: CircleAvatar(
                              radius: 10,
                              backgroundColor: Colors.black54,
                              child: Icon(Icons.zoom_in_rounded,
                                  size: 15, color: Colors.white))),
                    ]),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// 使用缩略图已经取回的原始字节，放大时不再请求网络。
class _ParcelPhoto extends StatefulWidget {
  const _ParcelPhoto({required this.bytes});
  final Uint8List bytes;
  @override
  State<_ParcelPhoto> createState() => _ParcelPhotoState();
}

class _ParcelPhotoState extends State<_ParcelPhoto> {
  @override
  void initState() {
    super.initState();
    StorageService.accountRevision.addListener(_close);
    CainiaoStore.revision.addListener(_close);
  }

  void _close() {
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    StorageService.accountRevision.removeListener(_close);
    CainiaoStore.revision.removeListener(_close);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: context.cardColor,
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: AppTheme.radiusLgAll),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
            child: Row(children: [
              Expanded(
                  child: Text(S.tr('入库照片'),
                      style: TextStyle(
                          fontSize: AppTheme.fontTitle,
                          fontWeight: FontWeight.w700,
                          color: context.textPrimary))),
              IconButton(
                  tooltip: S.tr('关闭'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop()),
            ])),
        Flexible(
            child: SizedBox(
                height: screen.height * .6,
                width: double.infinity,
                child: ColoredBox(
                    color: Colors.black,
                    child: InteractiveViewer(
                        maxScale: 5,
                        child: Image.memory(widget.bytes,
                            fit: BoxFit.contain,
                            cacheWidth: 1440,
                            errorBuilder: (_, __, ___) => const Center(
                                child: DeerArt(EmptyArtVariant.parcel))))))),
      ]),
    );
  }
}

class _PickedRow extends StatelessWidget {
  const _PickedRow({required this.parcel, this.onRemove});

  final CainiaoParcel parcel;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline_rounded,
              size: 16, color: context.textTertiary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              parcel.waybillNo.isEmpty ? S.tr('包裹') : parcel.waybillNo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: AppTheme.fontSmall, color: context.textTertiary),
            ),
          ),
          if (parcel.arrivedLabel.isNotEmpty)
            Flexible(
                child: Text(
              parcel.arrivedLabel,
              style: TextStyle(
                  fontSize: AppTheme.fontCaption, color: context.textTertiary),
            )),
          if (onRemove != null)
            SizedBox(
              width: 44,
              height: 44,
              child: IconButton(
                tooltip: S.tr('移除'),
                padding: EdgeInsets.zero,
                iconSize: 18,
                onPressed: onRemove,
                icon: Icon(Icons.close_rounded, color: context.textTertiary),
              ),
            ),
        ],
      ),
    );
  }
}
