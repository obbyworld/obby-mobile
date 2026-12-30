/// What a stranger can put into a chat: the text of a message, and the
/// addresses that come beside it.
typedef LeakMessage = ({
  String path,
  String text,
  String? avatar,
  String? previewImage,
  String? emojiPack,
  String? emojiImage,
});

/// One message for every way that content can make an app contact a host.
///
/// [originOf] gives the origin to use for each, so whoever listens there can
/// tell which one leaked.
List<LeakMessage> leakMessages(String Function(String path) originOf) {
  LeakMessage message(
    String path,
    String Function(String origin) text, {
    bool hasAvatar = false,
    bool hasPreview = false,
    bool hasEmoji = false,
  }) {
    final origin = originOf(path);
    return (
      path: path,
      text: text(origin),
      avatar: hasAvatar ? '$origin/avatar.png' : null,
      previewImage: hasPreview ? '$origin/preview.png' : null,
      emojiPack: hasEmoji ? '$origin/pack.json' : null,
      emojiImage: hasEmoji ? '$origin/emoji.png' : null,
    );
  }

  return [
    message('image', (o) => '$o/a.png'),
    message('picture', (o) => '![cat]($o/a.png)'),
    message('picture-title', (o) => '![cat]($o/a.png "title")'),
    message('picture-link', (o) => '[![cat]($o/a.png)]($o/b)'),
    message('avatar', (o) => 'look at my avatar', hasAvatar: true),
    message('emoji', (o) => 'hello :wave: :wave:', hasEmoji: true),
    message('preview', (o) => '$o/article', hasPreview: true),
    message('favicon', (o) => '$o/'),
    message('video', (o) => '$o/a.mp4 $o/a.webm $o/a.mov'),
    message('audio', (o) => '$o/a.mp3 $o/a.ogg'),
    message('playlist', (o) => '$o/a.m3u8 $o/a.mpd $o/a.pls'),
    message('svg', (o) => '![x]($o/a.svg)'),
    message('pdf', (o) => '$o/a.pdf'),
    message('html-image', (o) => '<img src="$o/a.png"><picture>'),
    message('html-frame', (o) => '<iframe src="$o/"></iframe>'),
    message('html-style', (o) => '<b style="background:url($o/a.png)">x</b>'),
    message('html-link', (o) => '<link rel="stylesheet" href="$o/a.css">'),
    message(
      'attribute',
      (o) => '[x]($o/a "\\" style=\\"background:url($o/b)")',
    ),
    message(
      'code-language',
      (o) => '```" style="background:url($o/a)\ncode\n```',
    ),
    message('code', (o) => '```html\n<img src="$o/a.png">\n```'),
    message('table', (o) => '| a |\n|--|\n| ![x]($o/a.png) |'),
    message('quote', (o) => '> ![x]($o/a.png)\n> $o/b.gif'),
    message('heading', (o) => '# ![x]($o/a.png)'),
    message('reference', (o) => '![x][1]\n\n[1]: $o/a.png'),
    message('link', (o) => '[look here]($o/page)'),
    message('login', (o) => o.replaceFirst('://', '://user@')),
    message('capital', (o) => o.replaceFirst('http', 'HTTP')),
    message('no-scheme', (o) => o.replaceFirst(RegExp('^https?:'), '')),
    message('backslash', (o) => o.replaceFirst('://', r':\\')),
    message('websocket', (o) => o.replaceFirst('http', 'ws')),
    message('file', (o) => o.replaceFirst(RegExp('^https?'), 'file')),
    message('share', (o) => '\\\\${Uri.parse(o).host}\\share\\a.png'),
    message('stun', (o) => 'stun:${Uri.parse(o).host}:3478'),
    message('irc', (o) => 'irc://${Uri.parse(o).host}/chat'),
    message('mail', (o) => 'mailto:a@${Uri.parse(o).host}'),
    message('styled', (o) => '\x02\x0304,01$o/a.png\x03\x02'),
    message('everything', (o) => '$o/a.gif', hasAvatar: true, hasPreview: true),
  ];
}
