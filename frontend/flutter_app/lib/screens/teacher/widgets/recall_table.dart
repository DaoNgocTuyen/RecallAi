import 'package:flutter/material.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/widgets/recall_widgets.dart';

class RecallTable extends StatelessWidget {
  const RecallTable({super.key, required this.headers, required this.rows});
  final List<String> headers;
  final List<List<Widget>> rows;

  TableColumnWidth _columnWidth(int i) {
    final h = headers[i];
    if (h.isEmpty) {
      return i == 0 ? const FixedColumnWidth(56) : const IntrinsicColumnWidth();
    }
    if (h == 'Trạng thái' || h == 'Duyệt' || h == 'Xu hướng') {
      return const IntrinsicColumnWidth();
    }
    if (h == 'Câu hỏi' ||
        h == 'Lớp học' ||
        h == 'Bài kiểm tra' ||
        h == 'Học sinh / Sinh viên') {
      return const FlexColumnWidth(2.2);
    }
    if (h == 'Môn / Lớp' || h == 'Hoạt động gần nhất') {
      return const FlexColumnWidth(1.6);
    }
    if (h == 'Thành viên' || h == 'Bài nộp' || h == 'Độ khó') {
      return const FlexColumnWidth(1.0);
    }
    return const FlexColumnWidth(1.2);
  }

  @override
  Widget build(BuildContext context) => RecallCard(
    padding: 0,
    child: LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: c.maxWidth < 1000 ? 1100 : c.maxWidth,
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: {
              for (var i = 0; i < headers.length; i++) i: _columnWidth(i),
            },
            border: const TableBorder(
              horizontalInside: BorderSide(color: RecallColors.border),
            ),
            children: [
              TableRow(
                decoration: const BoxDecoration(color: RecallColors.background),
                children: [
                  for (final h in headers)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Text(
                        h,
                        softWrap: false,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
              for (final row in rows)
                TableRow(
                  children: [
                    for (var i = 0; i < row.length; i++)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: i == 0 && headers[i].isEmpty ? 8 : 16,
                          vertical: 16,
                        ),
                        child: i == headers.length - 1 && headers[i].isEmpty
                            ? Align(
                                alignment: Alignment.centerRight,
                                child: row[i],
                              )
                            : row[i] is Pill
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: row[i],
                              )
                            : row[i],
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
