enum CodeRole { plain, comment, string, number, keyword }

typedef CodeRun = ({String text, CodeRole role});

const _slashLanguages = {
  'c', 'cc', 'cpp', 'cs', 'csharp', 'css', 'dart', 'go', 'h', 'hpp', 'java', //
  'javascript', 'js', 'jsx', 'json', 'kotlin', 'kt', 'php', 'rs', 'rust', //
  'scala', 'scss', 'swift', 'ts', 'tsx', 'typescript', //
};
const _hashLanguages = {
  'bash', 'dockerfile', 'elixir', 'ini', 'makefile', 'nix', 'perl', 'py', //
  'python', 'r', 'rb', 'ruby', 'sh', 'shell', 'toml', 'yaml', 'yml', 'zsh', //
};
const _dashLanguages = {'haskell', 'hs', 'lua', 'sql'};
const _tagLanguages = {'html', 'svg', 'xml'};

const _keywords = {
  'abstract', 'and', 'as', 'async', 'await', 'begin', 'break', 'case', //
  'catch', 'class', 'const', 'continue', 'def', 'default', 'defer', //
  'delete', 'do', 'done', 'elif', 'else', 'elsif', 'end', 'enum', 'esac', //
  'except', 'export', 'extends', 'extern', 'false', 'fi', 'final', //
  'finally', 'fn', 'for', 'foreach', 'from', 'func', 'function', 'go', //
  'if', 'impl', 'implements', 'import', 'in', 'interface', 'is', 'lambda', //
  'let', 'local', 'loop', 'match', 'mod', 'module', 'mut', 'namespace', //
  'new', 'nil', 'none', 'not', 'null', 'or', 'override', 'package', 'pass', //
  'private', 'protected', 'pub', 'public', 'raise', 'repeat', 'return', //
  'self', 'static', 'struct', 'super', 'switch', 'then', 'this', 'throw', //
  'trait', 'true', 'try', 'type', 'typedef', 'typeof', 'undefined', //
  'union', 'unless', 'until', 'use', 'using', 'val', 'var', 'void', 'when', //
  'where', 'while', 'with', 'yield', //
};
const _queryKeywords = {
  'alter', 'by', 'create', 'drop', 'group', 'having', 'index', 'insert', //
  'into', 'join', 'key', 'left', 'limit', 'on', 'order', 'primary', //
  'select', 'set', 'table', 'update', 'values', 'view', //
};

final RegExp _slash = _pattern(r'//.*|/\*[^]*?(?:\*/|$(?![^]))');
final RegExp _hash = _pattern('#.*');
final RegExp _dash = _pattern(r'--.*|/\*[^]*?(?:\*/|$(?![^]))');
final RegExp _tag = _pattern(r'<!--[^]*?(?:-->|$(?![^]))');

/// Every part takes at least what it looked at, so the time grows with the
/// length of the code and nothing else.
RegExp _pattern(String comment) => RegExp(
  '($comment)'
  r'''|("(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?|`(?:[^`\\]|\\[^])*`?)'''
  r'|(?<![\w.])(\d[\w.]*)'
  r'|([A-Za-z_]\w*)',
  multiLine: true,
);

/// Splits [code] by what each part is. Code without a known [language] stays
/// plain, since a guess would colour logs and prose at random.
List<CodeRun> colorCode(String code, String? language) {
  final name = language?.toLowerCase();
  if (name == 'diff' || name == 'patch') return _colorDiff(code);
  final pattern = switch (name) {
    _ when _slashLanguages.contains(name) => _slash,
    _ when _hashLanguages.contains(name) => _hash,
    _ when _dashLanguages.contains(name) => _dash,
    _ when _tagLanguages.contains(name) => _tag,
    _ => null,
  };
  if (pattern == null) return [(text: code, role: CodeRole.plain)];

  final runs = <CodeRun>[];
  var end = 0;
  for (final match in pattern.allMatches(code)) {
    final role = switch (match) {
      _ when match[1] != null => CodeRole.comment,
      _ when match[2] != null => CodeRole.string,
      _ when match[3] != null => CodeRole.number,
      _ when _isKeyword(match[0]!, name) => CodeRole.keyword,
      _ => null,
    };
    if (role == null) continue;
    if (match.start > end) {
      runs.add((text: code.substring(end, match.start), role: CodeRole.plain));
    }
    runs.add((text: match[0]!, role: role));
    end = match.end;
  }
  if (end < code.length) {
    runs.add((text: code.substring(end), role: CodeRole.plain));
  }
  return runs;
}

bool _isKeyword(String word, String? language) {
  if (language != 'sql') return _keywords.contains(word);
  final lower = word.toLowerCase();
  return _keywords.contains(lower) || _queryKeywords.contains(lower);
}

List<CodeRun> _colorDiff(String code) => [
  for (final line in code.split(RegExp(r'(?<=\n)')))
    (
      text: line,
      role: switch (line) {
        _ when line.startsWith('+') => CodeRole.string,
        _ when line.startsWith('-') => CodeRole.number,
        _ when line.startsWith('@@') => CodeRole.comment,
        _ => CodeRole.plain,
      },
    ),
];
