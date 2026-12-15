enum CameraFeedType {
  hls,
  mp4,
  image;

  static CameraFeedType fromWire(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'hls':
        return CameraFeedType.hls;
      case 'mp4':
        return CameraFeedType.mp4;
      default:
        return CameraFeedType.image;
    }
  }

  bool get isVideo => this == CameraFeedType.hls || this == CameraFeedType.mp4;

  String get displayLabel {
    switch (this) {
      case CameraFeedType.hls:
        return 'Live Video (HLS)';
      case CameraFeedType.mp4:
        return 'Video Clip (MP4)';
      case CameraFeedType.image:
        return 'Periodic Still Image';
    }
  }

  String get shortTag {
    switch (this) {
      case CameraFeedType.hls:
        return 'LIVE HLS';
      case CameraFeedType.mp4:
        return 'VIDEO';
      case CameraFeedType.image:
        return 'STILL';
    }
  }
}

enum CameraStatus {
  online,
  offline,
  unknown;

  static CameraStatus fromWire(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'online':
        return CameraStatus.online;
      case 'offline':
        return CameraStatus.offline;
      default:
        return CameraStatus.unknown;
    }
  }

  String get label {
    switch (this) {
      case CameraStatus.online:
        return 'Online';
      case CameraStatus.offline:
        return 'Offline';
      case CameraStatus.unknown:
        return 'Unverified';
    }
  }
}

enum CameraFeedFilter {
  all('All'),
  liveVideo('Live Video'),
  stillImages('Still Images'),
  online('Online'),
  offline('Offline');

  final String label;
  const CameraFeedFilter(this.label);
}

class PublicCamera {
  final String id;
  final String name;
  final String street;
  final String city;
  final String state;
  final String country;
  final String countryCode;
  final String provider;
  final String license;
  final String credit;
  final double lat;
  final double lon;
  final CameraFeedType feedType;
  CameraStatus status;
  DateTime? lastCheckedAt;
  DateTime? lastUpdatedAt;
  String? lastError;
  final int frameRefreshMs;
  final double? headingDeg;
  final String? framePath;
  final String? mediaPath;
  final double? distanceKm;

  PublicCamera({
    required this.id,
    required this.name,
    this.street = '',
    this.city = '',
    this.state = '',
    this.country = '',
    this.countryCode = '',
    required this.provider,
    this.license = '',
    this.credit = '',
    required this.lat,
    required this.lon,
    required this.feedType,
    this.status = CameraStatus.unknown,
    this.lastCheckedAt,
    this.lastUpdatedAt,
    this.lastError,
    this.frameRefreshMs = 60000,
    this.headingDeg,
    this.framePath,
    this.mediaPath,
    this.distanceKm,
  });

  factory PublicCamera.fromJson(Map<String, dynamic> json) {
    DateTime? parseDt(dynamic v) {
      if (v is! String || v.trim().isEmpty) return null;
      return DateTime.tryParse(v);
    }

    return PublicCamera(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Public Camera',
      street: json['street']?.toString() ?? '',
      city: json['city']?.toString() ?? '',
      state: json['state']?.toString() ?? '',
      country: json['country']?.toString() ?? '',
      countryCode: json['countryCode']?.toString() ?? '',
      provider: json['provider']?.toString() ?? 'Unknown Provider',
      license: json['license']?.toString() ?? '',
      credit: json['credit']?.toString() ?? '',
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      feedType: CameraFeedType.fromWire(json['feedType']?.toString()),
      status: CameraStatus.fromWire(json['status']?.toString()),
      lastCheckedAt: parseDt(json['lastCheckedAt']),
      lastUpdatedAt: parseDt(json['lastUpdatedAt']),
      lastError: json['lastError']?.toString(),
      frameRefreshMs: (json['frameRefreshMs'] as num?)?.toInt() ?? 60000,
      headingDeg: (json['headingDeg'] as num?)?.toDouble(),
      framePath: json['framePath']?.toString(),
      mediaPath: json['mediaPath']?.toString(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble(),
    );
  }

  PublicCamera copyWith({
    CameraStatus? status,
    DateTime? lastCheckedAt,
    DateTime? lastUpdatedAt,
    String? lastError,
    double? distanceKm,
  }) {
    return PublicCamera(
      id: id,
      name: name,
      street: street,
      city: city,
      state: state,
      country: country,
      countryCode: countryCode,
      provider: provider,
      license: license,
      credit: credit,
      lat: lat,
      lon: lon,
      feedType: feedType,
      status: status ?? this.status,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      lastError: lastError ?? this.lastError,
      frameRefreshMs: frameRefreshMs,
      headingDeg: headingDeg,
      framePath: framePath,
      mediaPath: mediaPath,
      distanceKm: distanceKm ?? this.distanceKm,
    );
  }

  String get locationLine {
    final parts = <String>[];
    for (final p in [city, state, country]) {
      final clean = p.trim();
      if (clean.isEmpty) continue;
      if (!parts.any((e) => e.toLowerCase() == clean.toLowerCase())) {
        parts.add(clean);
      }
    }
    return parts.join(', ');
  }

  String get refreshScheduleNote {
    if (feedType == CameraFeedType.hls) return 'Continuous HLS live feed';
    if (feedType == CameraFeedType.mp4) {
      return 'Refreshed MP4 traffic clip (~${(frameRefreshMs / 1000).round()}s)';
    }
    final sec = (frameRefreshMs / 1000).round();
    return sec >= 60
        ? 'Still snapshot updated ~every ${(sec / 60).round()}m'
        : 'Still snapshot updated ~every ${sec}s';
  }
}

class CountBucket {
  final String name;
  final int count;

  const CountBucket({required this.name, required this.count});

  factory CountBucket.fromJson(Map<String, dynamic> json) {
    return CountBucket(
      name: json['name']?.toString() ?? '',
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class CameraCatalogSummary {
  final int total;
  final int liveVideo;
  final int hls;
  final int mp4;
  final int stillImage;
  final int online;
  final int offline;
  final int unknown;
  final List<CountBucket> countries;
  final List<CountBucket> providers;

  const CameraCatalogSummary({
    this.total = 0,
    this.liveVideo = 0,
    this.hls = 0,
    this.mp4 = 0,
    this.stillImage = 0,
    this.online = 0,
    this.offline = 0,
    this.unknown = 0,
    this.countries = const [],
    this.providers = const [],
  });

  factory CameraCatalogSummary.fromJson(Map<String, dynamic> json) {
    return CameraCatalogSummary(
      total: (json['total'] as num?)?.toInt() ?? 0,
      liveVideo: (json['liveVideo'] as num?)?.toInt() ?? 0,
      hls: (json['hls'] as num?)?.toInt() ?? 0,
      mp4: (json['mp4'] as num?)?.toInt() ?? 0,
      stillImage: (json['stillImage'] as num?)?.toInt() ?? 0,
      online: (json['online'] as num?)?.toInt() ?? 0,
      offline: (json['offline'] as num?)?.toInt() ?? 0,
      unknown: (json['unknown'] as num?)?.toInt() ?? 0,
      countries: (json['countries'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(CountBucket.fromJson)
          .toList(),
      providers: (json['providers'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(CountBucket.fromJson)
          .toList(),
    );
  }
}

class GeocodedPlace {
  final String name;
  final String label;
  final String city;
  final String state;
  final String country;
  final String countryCode;
  final String type;
  final double lat;
  final double lon;

  const GeocodedPlace({
    required this.name,
    required this.label,
    this.city = '',
    this.state = '',
    this.country = '',
    this.countryCode = '',
    this.type = 'place',
    required this.lat,
    required this.lon,
  });

  factory GeocodedPlace.fromJson(Map<String, dynamic> json) {
    return GeocodedPlace(
      name: json['name']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      city: json['city']?.toString() ?? '',
      state: json['state']?.toString() ?? '',
      country: json['country']?.toString() ?? '',
      countryCode: json['countryCode']?.toString() ?? '',
      type: json['type']?.toString() ?? 'place',
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
    );
  }
}

class StreetLevelPhoto {
  final String id;
  final String provider;
  final double lat;
  final double lon;
  final double distanceKm;
  final DateTime? capturedAt;
  final String author;
  final String license;
  final String imagePath;
  final String thumbPath;

  const StreetLevelPhoto({
    required this.id,
    required this.provider,
    required this.lat,
    required this.lon,
    required this.distanceKm,
    this.capturedAt,
    required this.author,
    required this.license,
    required this.imagePath,
    required this.thumbPath,
  });

  factory StreetLevelPhoto.fromJson(Map<String, dynamic> json) {
    return StreetLevelPhoto(
      id: json['id']?.toString() ?? '',
      provider: json['provider']?.toString() ?? 'Street-Level Photo',
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0.0,
      capturedAt: json['capturedAt'] is String
          ? DateTime.tryParse(json['capturedAt'] as String)
          : null,
      author: json['author']?.toString() ?? 'Contributor',
      license: json['license']?.toString() ?? 'CC BY-SA 4.0',
      imagePath: json['imagePath']?.toString() ?? '',
      thumbPath: json['thumbPath']?.toString() ?? '',
    );
  }
}
