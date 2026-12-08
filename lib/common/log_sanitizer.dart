/// 日志脱敏。
///
/// 日志里经常会带上完整链接（订阅地址、API 地址、带 token 的请求），
/// 这些一旦被导出或者被他人看到，等于把账号凭据直接交出去。
///
/// 这里做的是「抹掉密钥、保留结构」：
/// - 链接：保留协议和域名，路径与参数全部替换成 ***
/// - 查询参数里的 token/key/password/sign 等：值替换成 ***
/// - Authorization / Bearer 凭据：替换成 ***
/// - 邮箱：本地部分替换成 ***
/// - UUID、长串 base64：整段替换成 ***
///
/// 不整体隐藏域名是有意的：排查 DNS、连通性问题时需要看到连的是哪个域，
/// 真正能被利用的是路径里的 token，那部分已经抹掉了。
library;

const String _mask = '***';

final RegExp _urlPattern = RegExp(
  r'(https?://)([^\s/?#]+)([^\s]*)?',
  caseSensitive: false,
);

final RegExp _sensitiveQueryPattern = RegExp(
  r'([?&](?:token|access_token|refresh_token|key|api_key|apikey|password|passwd|pwd|secret|sign|signature|auth|authorization|sub|subscribe|uuid|code|session|ticket)=)[^&\s#]+',
  caseSensitive: false,
);

final RegExp _bearerPattern = RegExp(
  r'(bearer\s+)[A-Za-z0-9._~+/=-]{8,}',
  caseSensitive: false,
);

final RegExp _basicAuthPattern = RegExp(
  r'(basic\s+)[A-Za-z0-9+/=]{8,}',
  caseSensitive: false,
);

final RegExp _headerCredentialPattern = RegExp(
  r'((?:token|password|passwd|secret|api[-_]?key)\s*[:=]\s*)["' "'" r']?[^\s,;"' "'" r']{6,}',
  caseSensitive: false,
);

final RegExp _emailPattern = RegExp(
  r'([A-Za-z0-9._%+-])[A-Za-z0-9._%+-]*(@[A-Za-z0-9.-]+\.[A-Za-z]{2,})',
);

final RegExp _uuidPattern = RegExp(
  r'\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b',
);

/// 长串无空格字符（base64 / 哈希 / 订阅里的 userinfo），保留前后各 4 位便于比对
final RegExp _longTokenPattern = RegExp(
  r'\b[A-Za-z0-9+/_-]{32,}={0,2}',
);

String _maskUrl(Match match) {
  final scheme = match.group(1) ?? '';
  // 域名也一起抹掉：日志被截图/导出时，域名本身就是可用情报
  return '${scheme}$_mask';
}

/// 裸域名（不带协议）也要抹掉，例如 `host: api.example.com, port: 443`
final RegExp _domainPattern = RegExp(
  r'\b(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+(?:[a-zA-Z]{2,24})\b',
);

/// 这些不是域名，是文件名/扩展名，放过
const Set<String> _fileExtensions = {
  'dart', 'yaml', 'yml', 'json', 'bin', 'log', 'txt', 'md', 'lock',
  'go', 'kt', 'swift', 'java', 'py', 'sh', 'gradle', 'plist',
  'png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'ico',
  'zip', 'jar', 'exe', 'dmg', 'apk', 'so', 'dll', 'dylib', 'ttf',
  'xcodeproj', 'framework', 'app', 'pbxproj', 'xcconfig', 'entitlements',
};

String _maskDomain(Match match) {
  final value = match.group(0)!;
  final lastDot = value.lastIndexOf('.');
  if (lastDot <= 0) return value;
  final tld = value.substring(lastDot + 1).toLowerCase();
  if (_fileExtensions.contains(tld)) return value;
  // 版本号形式（1.2.3）不处理
  if (RegExp(r'^[0-9.]+$').hasMatch(value)) return value;
  return _mask;
}

/// 脱敏一条日志。已经是脱敏结果的文本再跑一次不会继续变化。
String sanitizeLogPayload(String? payload) {
  if (payload == null || payload.isEmpty) {
    return payload ?? '';
  }
  var text = payload;

  text = text.replaceAllMapped(_urlPattern, _maskUrl);
  text = text.replaceAllMapped(_domainPattern, _maskDomain);
  text = text.replaceAllMapped(
    _sensitiveQueryPattern,
    (m) => '${m.group(1)}$_mask',
  );
  text = text.replaceAllMapped(_bearerPattern, (m) => '${m.group(1)}$_mask');
  text = text.replaceAllMapped(_basicAuthPattern, (m) => '${m.group(1)}$_mask');
  text = text.replaceAllMapped(
    _headerCredentialPattern,
    (m) => '${m.group(1)}$_mask',
  );
  text = text.replaceAllMapped(_emailPattern, (m) => '${m.group(1)}$_mask${m.group(2)}');
  text = text.replaceAll(_uuidPattern, _mask);
  text = text.replaceAllMapped(_longTokenPattern, (m) {
    final value = m.group(0)!;
    return '${value.substring(0, 4)}$_mask';
  });

  return text;
}
