import 'transcript_line.dart';

/// النص الخالص للنسخ والمشاركة: سطر لكل جملة، الآيات بين « »، بلا أوقات.
String exportText(List<TranscriptLine> lines) =>
    lines.map((l) => l.rendered).join('\n');
