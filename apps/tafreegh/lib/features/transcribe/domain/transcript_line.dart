/// نوع سطر في التفريغ.
enum LineKind { normal, ayah }

/// سطر ناتج. نص الآية هو نص المصحف الأصلي بلا علامتي التنصيص؛ [rendered]
/// يضيف « » للعرض والتصدير.
class TranscriptLine {
  const TranscriptLine(this.kind, this.text);
  const TranscriptLine.normal(String text) : this(LineKind.normal, text);
  const TranscriptLine.ayah(String text) : this(LineKind.ayah, text);

  final LineKind kind;
  final String text;

  String get rendered => kind == LineKind.ayah ? '«$text»' : text;

  @override
  bool operator ==(Object other) =>
      other is TranscriptLine && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => 'TranscriptLine(${kind.name}, $text)';
}
