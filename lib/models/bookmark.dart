/// A saved reading bookmark pointing to a specific page and sentence inside a PDF.
class Bookmark {
  const Bookmark({
    this.id,
    required this.documentId,
    required this.pageIndex,
    required this.sentenceIndex,
    required this.label,
    required this.snippet,
    required this.createdAt,
  });

  final int? id;
  final String documentId;
  final int pageIndex;
  final int sentenceIndex;
  final String label;
  final String snippet;
  final DateTime createdAt;

  Map<String, Object?> toDbMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'document_id': documentId,
      'page_index': pageIndex,
      'sentence_index': sentenceIndex,
      'label': label,
      'snippet': snippet,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  factory Bookmark.fromDbMap(Map<String, Object?> map) {
    return Bookmark(
      id: map['id'] as int?,
      documentId: map['document_id']! as String,
      pageIndex: map['page_index']! as int,
      sentenceIndex: map['sentence_index']! as int,
      label: map['label']! as String,
      snippet: map['snippet']! as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as int?) ?? 0,
      ),
    );
  }
}
