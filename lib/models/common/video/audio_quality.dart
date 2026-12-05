final class AudioQuality {
  final int code;
  final String desc;

  /// 音质优先级，数值越大音质越高。未知音质为 0。
  final int rank;

  const AudioQuality(this.code, this.desc, {this.rank = 0});

  @override
  String toString() => 'code: $code, desc: $desc';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is AudioQuality && code == other.code;

  @override
  int get hashCode => code.hashCode;

  static const AudioQuality u_100010 = .new(100010, '100010');
  static const AudioQuality u_100009 = .new(100009, '100009');
  static const AudioQuality u_100008 = .new(100008, '100008');
  static const AudioQuality hiRes = .new(30251, 'Hi-Res无损', rank: 60);
  static const AudioQuality dolby_30250 = .new(30250, '杜比全景声', rank: 50);
  static const AudioQuality dolby_30255 = .new(30255, '杜比全景声', rank: 50);
  static const AudioQuality k192 = .new(30280, '192K', rank: 40);
  static const AudioQuality k132 = .new(30232, '132K', rank: 30);
  static const AudioQuality k64 = .new(30216, '64K', rank: 20);

  static const List<AudioQuality> values = [
    u_100010,
    u_100009,
    u_100008,
    hiRes,
    dolby_30250,
    dolby_30255,
    k192,
    k132,
    k64,
  ];

  static final _codeMap = {for (final i in values) i.code: i};

  static AudioQuality fromCode(int code) =>
      _codeMap[code] ?? AudioQuality(code, '未知($code)');
}
