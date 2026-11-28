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
  var authority = match.group(2) ?? '';
  final rest = match.group(3) ?? '';
  // user:pass@host 形式，凭据整段抹掉
  if (authority.contains('@')) {
    authority = '$_mask@${authority.split('@').last}';
  }
  if (rest.isEmpty || rest == '/') {
    return '$scheme$authority';
  }
  return '$scheme$authority/$_mask';
}

/// 脱敏一条日志。已经是脱敏结果的文本再跑一次不会继续变化。
String sanitizeLogPayload(String? payload) {
  if (payload == null || payload.isEmpty) {
    return payload ?? '';
  }
  var text = payload;

  text = text.replaceAllMapped(_urlPattern, _maskUrl);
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
