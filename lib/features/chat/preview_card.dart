import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/ui/message_text/raw_text.dart';
import 'package:obby_mobile/ui/message_text/text_direction.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

const _imageSize = 80.0;
const _mostWidth = 420.0;

/// What the server found at the first link of a message. We never look there
/// ourselves.
class PreviewCard extends StatelessWidget {
  const new(
    this.preview, {
    required this.address,
    required this.scope,
    super.key,
  });

  final LinkPreview preview;
  final String? address;

  final ChatScope scope;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final title = _shown(preview.title, mostLines: 2);
    final snippet = _shown(preview.snippet ?? '', mostLines: 3);
    final image = switch (preview.image) {
      final image? => scope.previewImages?.call(context, image),
      null => null,
    };
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _mostWidth),
        child: Material(
          color: ObbyColors.of(context).pane,
          borderRadius: BorderRadius.circular(ObbyRadius.control),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: switch (address) {
              final address? => () => openChatLink(
                context,
                scope.onIrcLink,
                address,
                title,
              ),
              null => null,
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          title,
                          textDirection: directionOfText(title),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelLarge,
                        ),
                        if (snippet.isNotEmpty)
                          Text(
                            snippet,
                            textDirection: directionOfText(snippet),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  if (image != null)
                    ExcludeSemantics(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox.square(
                          dimension: _imageSize,
                          child: image,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _shown(String text, {required int mostLines}) =>
      RawText(text.trim(), mostCharacters: 300, mostLines: mostLines).text;
}
