import 'dart:convert';

/// Teacher-created content only. No student IDs, attendance, grades or session scores.
class ActivityContent {
  ActivityContent({required this.id, required this.title, required Iterable<String> entries})
    : entries = List.unmodifiable(entries);
  final String id, title;
  final List<String> entries;

  static List<String> parse(String source) => source.split(RegExp(r'[\r\n]+'))
    .map((e)=>e.trim()).where((e)=>e.isNotEmpty).toSet().toList();
  static String? validate(String title, List<String> entries) {
    if (title.trim().isEmpty || title.trim().length > 60) return 'Use a title of 1–60 characters.';
    if (entries.length < 2 || entries.length > 24 || entries.any((e)=>e.isEmpty || e.length > 80)) {
      return 'Use 2–24 distinct entries of at most 80 characters.';
    }
    if (entries.toSet().length != entries.length) return 'Entries must be distinct.';
    return null;
  }
  Map<String,dynamic> toJson() => {'id':id,'title':title,'entries':entries};
  factory ActivityContent.fromJson(Map<String,dynamic> json) {
    final item = ActivityContent(id:json['id'] as String,title:json['title'] as String,
      entries:(json['entries'] as List).cast<String>());
    if (item.id.isEmpty || validate(item.title,item.entries)!=null) {
      throw const FormatException('Invalid saved activity');
    }
    return item;
  }
}

abstract interface class ActivityLibraryStore {
  Future<String?> read();
  Future<void> write(String data);
}

/// Used by isolated demos and tests. Production injects an owner-scoped adapter.
class MemoryActivityLibraryStore implements ActivityLibraryStore {
  String? _data;
  @override Future<String?> read() async => _data;
  @override Future<void> write(String data) async { _data=data; }
}

class ActivityLibrary {
  ActivityLibrary({ActivityLibraryStore? store}) : _store=store??MemoryActivityLibraryStore();
  final ActivityLibraryStore _store;
  List<ActivityContent> _items=const [];
  bool _loaded=false, _writing=false;
  Future<void>? _loading;
  List<ActivityContent> get items => List.unmodifiable(_items);
  static const maxItems=100;

  Future<void> load() async {
    if (_loaded) return;
    final pending=_loading ??= _read();
    try { await pending; }
    finally { if (identical(_loading,pending)) _loading=null; }
  }

  Future<void> _read() async {
    final raw=await _store.read();
    if (raw!=null) {
      final decoded=jsonDecode(raw);
      if (decoded is! List || decoded.length>maxItems) throw const FormatException('Invalid activity library');
      final parsed=decoded.map((e)=>ActivityContent.fromJson(Map<String,dynamic>.from(e as Map))).toList();
      if (parsed.map((e)=>e.id).toSet().length!=parsed.length) throw const FormatException('Duplicate activity IDs');
      _items=List.unmodifiable(parsed);
    }
    _loaded=true;
  }

  Future<void> save({String? id,required String title,required String source}) async {
    await load();
    final entries=ActivityContent.parse(source);
    final error=ActivityContent.validate(title,entries);
    if(error!=null) throw FormatException(error);
    final next=List<ActivityContent>.of(_items);
    if(id!=null) {
      final index=next.indexWhere((e)=>e.id==id);
      if(index<0) throw const FormatException('This activity no longer exists.');
      next[index]=ActivityContent(id:id,title:title.trim(),entries:entries);
    } else {
      if(next.length>=maxItems) throw const FormatException('Library is full (100 sets).');
      var newId=DateTime.now().microsecondsSinceEpoch.toString();
      while(next.any((e)=>e.id==newId)) {newId+='x';}
      next.add(ActivityContent(id:newId,title:title.trim(),entries:entries));
    }
    await _commit(next);
  }

  Future<void> remove(String id) async {
    await load();
    await _commit(_items.where((e)=>e.id!=id).toList());
  }

  Future<void> _commit(List<ActivityContent> next) async {
    if(_writing) throw StateError('A library change is already being saved.');
    _writing=true;
    try {
      await _store.write(jsonEncode(next.map((e)=>e.toJson()).toList()));
      _items=List.unmodifiable(next);
    } finally { _writing=false; }
  }
}
