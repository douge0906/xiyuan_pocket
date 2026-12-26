/// 菜鸟驿站包裹与身份码的数据模型。
///
/// 字段与上游 mtop 返回一一对应（见 [CainiaoClient]）；这里只做类型收敛，
/// 不把原始 JSON 直接灌进界面。
library;

/// 快递公司编码 → 中文名。上游多数返回 ZTO/YTO 这类编码，展示前统一转中文。
const Map<String, String> cainiaoCarrierNames = {
  'ZTO': '中通快递',
  'ZTON': '中通快递',
  'YTO': '圆通速递',
  'STO': '申通快递',
  'YD': '韵达快递',
  'YUNDA': '韵达快递',
  'SF': '顺丰速运',
  'SFEXPRESS': '顺丰速运',
  'EMS': '邮政EMS',
  'YZPY': '邮政快递包裹',
  'CHINAPOST': '中国邮政',
  'POST': '中国邮政',
  'JD': '京东快递',
  'JDL': '京东快递',
  'JTSD': '极兔速递',
  'JT': '极兔速递',
  'JITU': '极兔速递',
  'HTKY': '百世快递',
  'BEST': '百世快递',
  'TTKDEX': '天天快递',
  'DBL': '德邦快递',
  'DEPPON': '德邦快递',
  'UC': '优速快递',
  'ZJS': '宅急送',
  'YTOEXPRESS': '圆通速递',
  'ZTOEXPRESS': '中通快递',
  'STOEXPRESS': '申通快递',
  'ETK': '百世快递',
  'FAST': '快捷快递',
  'KYE': '跨越速运',
  'ANE': '安能物流',
  'ANEKY': '安能快递',
  'CNSD': '菜鸟速递',
  'CAINIAO': '菜鸟速递',
};

/// 把快递公司编码转成中文名；已经是中文（含汉字）就原样返回，未知编码也原样返回。
String cainiaoCarrierName(String raw) {
  final code = raw.trim();
  if (code.isEmpty) return '';
  if (RegExp(r'[\u4e00-\u9fff]').hasMatch(code)) return code;
  return cainiaoCarrierNames[code.toUpperCase()] ?? code;
}

/// 一个待取/已取包裹。
class CainiaoParcel {
  const CainiaoParcel({
    required this.waybillNo,
    required this.stationName,
    required this.stationId,
    required this.pickupCode,
    required this.carrier,
    required this.receiverTail,
    required this.status,
    required this.picked,
    this.arrivedAt,
    this.signTime,
    this.imageUrl,
    this.stationAddress = '',
    this.removed = false,
  });

  /// 运单号（唯一 id）。
  final String waybillNo;

  /// 驿站名（展示用，如「西苑菜鸟驿站」）。
  final String stationName;

  /// 驿站 id（查物流详情要用）。
  final String stationId;

  /// 取件码（如 22-5-7603）。上游脱敏时保留原样（含 `*`），见 [masked]。
  final String pickupCode;

  /// 承运公司（中通快递 / 韵达快递 …）。
  final String carrier;

  /// 收件人手机尾号（仅展示）。
  final String receiverTail;

  /// 上游原始状态值（"3" 等）。
  final String status;

  /// 是否已取。
  final bool picked;

  /// 到站时间（本地时区，可空）。
  final DateTime? arrivedAt;

  /// 签收时间（已取包裹才有）。
  final DateTime? signTime;

  /// 入库照片（驿站拍的那张，可空）。
  final String? imageUrl;

  /// 驿站地址（列表展示用，可空）。
  final String stationAddress;

  /// 本机标记为已取 / 已移除：服务器仍可能返回它，但本地不再展示。
  ///
  /// 这是纯本机状态，不上传也不改上游单据；[CainiaoStore] 里另存运单号集合，
  /// 每次拉取后按集合过滤。旧缓存没有该字段时默认 false。
  final bool removed;

  /// 列表里给的是脱敏码（含 `*`），要向接口补全。
  bool get masked => pickupCode.contains('*');

  bool get hasPickupCode {
    final c = pickupCode.trim();
    return c.isNotEmpty && !c.contains('*');
  }

  /// 列表里展示的取件码：未补全时保留脱敏串，同时给出可扫码文本。
  ///
  /// 条形码只能编码 ASCII；取件码形如 `22-5-7603`，脱敏时含 `*`，
  /// 不能拿去出码（扫出来也取不到件）。
  String get barcodeValue => hasPickupCode ? pickupCode.trim() : '';

  /// 复制一份并替换若干字段（不可变模型用）。
  CainiaoParcel copyWith({
    String? pickupCode,
    String? carrier,
    String? stationName,
    String? stationId,
    String? stationAddress,
    String? receiverTail,
    String? status,
    bool? picked,
    DateTime? arrivedAt,
    DateTime? signTime,
    String? imageUrl,
    bool? removed,
  }) {
    return CainiaoParcel(
      waybillNo: waybillNo,
      stationName: stationName ?? this.stationName,
      stationId: stationId ?? this.stationId,
      pickupCode: pickupCode ?? this.pickupCode,
      carrier: carrier ?? this.carrier,
      receiverTail: receiverTail ?? this.receiverTail,
      status: status ?? this.status,
      picked: picked ?? this.picked,
      arrivedAt: arrivedAt ?? this.arrivedAt,
      signTime: signTime ?? this.signTime,
      imageUrl: imageUrl ?? this.imageUrl,
      stationAddress: stationAddress ?? this.stationAddress,
      removed: removed ?? this.removed,
    );
  }

  /// 运单号归一化（去空格、转大写），用于本机已取记录与搜索比对。
  String get normalizedWaybill => waybillNo.trim().toUpperCase();

  /// 手机尾号脱敏展示：`尾号 9463`，没有就空串。
  String get tailLabel {
    final t = receiverTail.trim();
    if (t.isEmpty) return '';
    return t.length <= 4 ? t : t.substring(t.length - 4);
  }

  /// 到站时间的友好文案：今天 14:32 / 昨天 18:05 / 12-24 09:10。
  String get arrivedLabel {
    final at = arrivedAt;
    if (at == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final hm = '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
    final diff = today.difference(day).inDays;
    if (diff == 0) return '今天 $hm';
    if (diff == 1) return '昨天 $hm';
    return '${at.month.toString().padLeft(2, '0')}-'
        '${at.day.toString().padLeft(2, '0')} $hm';
  }

  Map<String, dynamic> toJson() => {
        'waybillNo': waybillNo,
        'stationName': stationName,
        'stationId': stationId,
        'pickupCode': pickupCode,
        'carrier': carrier,
        'receiverTail': receiverTail,
        'status': status,
        'picked': picked,
        if (arrivedAt != null) 'arrivedAt': arrivedAt!.millisecondsSinceEpoch,
        if (signTime != null) 'signTime': signTime!.millisecondsSinceEpoch,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (stationAddress.isNotEmpty) 'stationAddress': stationAddress,
        if (removed) 'removed': true,
      };

  factory CainiaoParcel.fromJson(Map<String, dynamic> json) {
    final arrived = (json['arrivedAt'] as num?)?.toInt();
    final sign = (json['signTime'] as num?)?.toInt();
    return CainiaoParcel(
      waybillNo: (json['waybillNo'] ?? '').toString(),
      stationName: (json['stationName'] ?? '').toString(),
      stationId: (json['stationId'] ?? '').toString(),
      pickupCode: (json['pickupCode'] ?? '').toString(),
      carrier: (json['carrier'] ?? '').toString(),
      receiverTail: (json['receiverTail'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      picked: json['picked'] == true,
      arrivedAt: arrived == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(arrived),
      signTime: sign == null ? null : DateTime.fromMillisecondsSinceEpoch(sign),
      imageUrl: json['imageUrl']?.toString(),
      stationAddress: (json['stationAddress'] ?? '').toString(),
      removed: json['removed'] == true,
    );
  }
}

/// 一个驿站分组：同一驿站下的包裹。
class CainiaoStation {
  const CainiaoStation({
    required this.name,
    required this.address,
    required this.parcels,
  });

  final String name;
  final String address;
  final List<CainiaoParcel> parcels;

  List<CainiaoParcel> get waiting =>
      parcels.where((p) => !p.picked).toList(growable: false);
  List<CainiaoParcel> get picked =>
      parcels.where((p) => p.picked).toList(growable: false);
}

/// 身份码（亮码用）。
class CainiaoIdentity {
  const CainiaoIdentity({required this.code, required this.fetchedAt});

  final String code;
  final DateTime fetchedAt;

  /// 上游说 180 秒过期；留 10 秒余量给渲染与传输。
  static const Duration ttl = Duration(seconds: 170);

  Duration get remaining {
    final left = ttl - DateTime.now().difference(fetchedAt);
    return left.isNegative ? Duration.zero : left;
  }

  bool get expired => remaining <= Duration.zero;
}
