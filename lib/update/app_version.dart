const String kAppVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.0.0',
);

const String kDefaultUpdateRepository = String.fromEnvironment(
  'UPDATE_REPO',
  defaultValue: '0ZAWSZE0/asmr-sync',
);

final RegExp _semverPattern = RegExp(
  r'^[vV]?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$',
);

final RegExp _numericIdentifierPattern = RegExp(r'^\d+$');

class SemanticVersion implements Comparable<SemanticVersion> {
  const SemanticVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.prerelease = const <String>[],
  });

  final int major;
  final int minor;
  final int patch;
  final List<String> prerelease;

  bool get isPrerelease => prerelease.isNotEmpty;

  static SemanticVersion? tryParse(String raw) {
    final trimmed = raw.trim();
    final match = _semverPattern.firstMatch(trimmed);
    if (match == null) {
      return null;
    }
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) {
      return null;
    }
    final prereleaseGroup = match.group(4);
    final prerelease = prereleaseGroup == null || prereleaseGroup.isEmpty
        ? const <String>[]
        : prereleaseGroup.split('.');
    if (prerelease.any((part) => part.isEmpty)) {
      return null;
    }
    return SemanticVersion(
      major: major,
      minor: minor,
      patch: patch,
      prerelease: List<String>.unmodifiable(prerelease),
    );
  }

  static SemanticVersion parse(String raw) {
    final parsed = tryParse(raw);
    if (parsed == null) {
      throw FormatException('Invalid semantic version: "$raw"');
    }
    return parsed;
  }

  @override
  int compareTo(SemanticVersion other) {
    if (major != other.major) {
      return major.compareTo(other.major);
    }
    if (minor != other.minor) {
      return minor.compareTo(other.minor);
    }
    if (patch != other.patch) {
      return patch.compareTo(other.patch);
    }
    if (prerelease.isEmpty && other.prerelease.isEmpty) {
      return 0;
    }
    if (prerelease.isEmpty) {
      return 1;
    }
    if (other.prerelease.isEmpty) {
      return -1;
    }
    final minLength = prerelease.length < other.prerelease.length
        ? prerelease.length
        : other.prerelease.length;
    for (var i = 0; i < minLength; i++) {
      final left = prerelease[i];
      final right = other.prerelease[i];
      if (left == right) {
        continue;
      }
      final leftIsNum = _numericIdentifierPattern.hasMatch(left);
      final rightIsNum = _numericIdentifierPattern.hasMatch(right);
      if (leftIsNum && rightIsNum) {
        return int.parse(left).compareTo(int.parse(right));
      }
      if (leftIsNum) {
        return -1;
      }
      if (rightIsNum) {
        return 1;
      }
      return left.compareTo(right);
    }
    return prerelease.length.compareTo(other.prerelease.length);
  }

  String get normalized {
    final core = '$major.$minor.$patch';
    if (prerelease.isEmpty) {
      return core;
    }
    return '$core-${prerelease.join('.')}';
  }

  @override
  String toString() => normalized;

  @override
  bool operator ==(Object other) {
    return other is SemanticVersion && compareTo(other) == 0;
  }

  @override
  int get hashCode =>
      Object.hash(major, minor, patch, Object.hashAll(prerelease));
}

int compareSemanticVersions(String a, String b) {
  return SemanticVersion.parse(a).compareTo(SemanticVersion.parse(b));
}

bool isVersionNewer({required String current, required String candidate}) {
  final currentParsed = SemanticVersion.tryParse(current);
  final candidateParsed = SemanticVersion.tryParse(candidate);
  if (currentParsed == null || candidateParsed == null) {
    return false;
  }
  return candidateParsed.compareTo(currentParsed) > 0;
}

String stripLeadingVersionPrefix(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
    return trimmed.substring(1);
  }
  return trimmed;
}
