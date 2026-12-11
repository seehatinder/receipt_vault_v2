import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/shared/widgets/full_picture_viewer.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

class ReceiptAttachmentPreview extends StatelessWidget {
  const ReceiptAttachmentPreview({
    required this.attachment,
    this.height = 320,
    super.key,
  });

  final ReceiptAttachment attachment;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isPdf =
        attachment.mimeType == 'application/pdf' ||
        attachment.fileName.toLowerCase().endsWith('.pdf');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  isPdf ? Icons.picture_as_pdf_rounded : Icons.image_outlined,
                  color: AppColors.darkGoldText,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    attachment.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (attachment.segmentIndex > 0)
                  Text(
                    'Segment ${attachment.segmentIndex + 1}',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.mutedText),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: height,
            width: double.infinity,
            child: isPdf
                ? SfPdfViewer.memory(
                    attachment.fileBytes,
                    canShowScrollHead: true,
                    canShowScrollStatus: true,
                  )
                : InkWell(
                    onTap: () => FullPictureViewer.show(
                      context,
                      imageBytes: attachment.fileBytes,
                      title: attachment.fileName,
                    ),
                    child: ColoredBox(
                      color: AppColors.appSurface,
                      child: Image.memory(
                        attachment.fileBytes,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            const Center(
                              child: Text(
                                'Could not display this receipt image.',
                              ),
                            ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
