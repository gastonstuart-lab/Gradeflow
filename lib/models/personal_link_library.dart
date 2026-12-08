import 'dart:convert';

class PersonalLink {
  const PersonalLink(
      {required this.id,
      required this.name,
      required this.category,
      this.url,
      this.icon = 'link',
      this.image,
      this.fillImage = false,
      this.pinned = true});
  final String id, name, category, icon;
  final String? url, image;
  final bool fillImage, pinned;
  bool get builtIn => id.startsWith('tool:');
  PersonalLink copy(
          {String? name,
          String? category,
          String? icon,
          String? url,
          String? image,
          bool clearImage = false,
          bool? fillImage,
          bool? pinned}) =>
      PersonalLink(
          id: id,
          name: name ?? this.name,
          category: category ?? this.category,
          url: url ?? this.url,
          icon: icon ?? this.icon,
          image: clearImage ? null : image ?? this.image,
          fillImage: fillImage ?? this.fillImage,
          pinned: pinned ?? this.pinned);
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'url': url,
        'icon': icon,
        'image': image,
        'fillImage': fillImage,
        'pinned': pinned
      };
  factory PersonalLink.fromJson(Map<String, dynamic> j) => PersonalLink(
      id: j['id'] as String,
      name: j['name'] as String,
      category: j['category'] as String,
      url: j['url'] as String?,
      icon: j['icon'] as String,
      image: j['image'] as String?,
      fillImage: j['fillImage'] as bool,
      pinned: j['pinned'] as bool);
}

class PersonalLinkLibrary {
  PersonalLinkLibrary(
      {this.revision = 0, required this.links, required this.categories});
  final int revision;
  final List<PersonalLink> links;
  final List<String> categories;
  static const icons = [
    'website',
    'link',
    'globe',
    'book',
    'science',
    'music',
    'video',
    'folder',
    'school',
    'art',
    'star'
  ];
  static const toolIds = [
    'grades',
    'students',
    'studio',
    'classroom',
    'ied',
    'science'
  ];
  factory PersonalLinkLibrary.initial() => PersonalLinkLibrary(categories: [
        'Teaching tools',
        'Lesson resources',
        'School',
        'My links',
        'Uncategorised'
      ], links: const [
        PersonalLink(
            id: 'tool:grades',
            name: 'Grades',
            category: 'Teaching tools',
            icon: 'book'),
        PersonalLink(
            id: 'tool:students',
            name: 'Students',
            category: 'Teaching tools',
            icon: 'school'),
        PersonalLink(
            id: 'tool:studio',
            name: 'Whiteboard & PDF',
            category: 'Teaching tools',
            icon: 'art'),
        PersonalLink(
            id: 'tool:classroom',
            name: 'Classroom',
            category: 'Teaching tools',
            icon: 'school'),
        PersonalLink(
            id: 'tool:ied',
            name: 'IED Studio',
            category: 'Lesson resources',
            icon: 'globe'),
        PersonalLink(
            id: 'tool:science',
            name: 'Science',
            category: 'Lesson resources',
            icon: 'science'),
      ]);
  PersonalLinkLibrary copy({int? revision}) => PersonalLinkLibrary(
      revision: revision ?? this.revision,
      links: [...links],
      categories: [...categories]);
  Map<String, dynamic> toJson(String owner) => {
        'schema': 1,
        'ownerId': owner,
        'revision': revision,
        'links': links.map((x) => x.toJson()).toList(),
        'categories': categories
      };
  // Apply the default only to text entered in the link editor. Saved links
  // still have to pass website() with a complete http or https URL.
  static Uri websiteInput(String raw) {
    final input = raw.trim();
    final bareHost = RegExp(
      r'^(?:[a-z0-9-]+\.)+[a-z0-9-]+(?=[:/?#]|$)',
      caseSensitive: false,
    );
    return website(bareHost.hasMatch(input) ? 'https://$input' : input);
  }

  static Uri website(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        raw.contains(RegExp(r'[\x00-\x20]'))) {
      throw const FormatException(
          'Enter a valid http:// or https:// website address without a password.');
    }
    return uri;
  }

  static String urlKey(String raw) {
    final uri = website(raw);
    return uri
        .replace(fragment: '')
        .toString()
        .replaceFirst(RegExp(r'#.*$'), '')
        .replaceFirst(RegExp(r'/$'), '');
  }

  void validate(String owner) {
    if (owner.isEmpty ||
        owner.contains('/') ||
        revision < 0 ||
        links.length > 200 ||
        categories.length > 40 ||
        categories.map((c) => c.toLowerCase()).toSet().length !=
            categories.length ||
        !categories.contains('Uncategorised'))
      throw const FormatException('Invalid link library.');
    for (final c in categories) {
      if (c.trim().isEmpty ||
          c.length > 40 ||
          ['all', 'pinned'].contains(c.toLowerCase()))
        throw const FormatException(
            'Use unique category names up to 40 characters.');
    }
    final ids = <String>{}, urls = <String>{};
    for (final x in links) {
      if (!ids.add(x.id) ||
          x.id.isEmpty ||
          x.name.trim().isEmpty ||
          x.name.length > 48 ||
          !categories.contains(x.category) ||
          !icons.contains(x.icon)) {
        throw const FormatException('Check link names and categories.');
      }
      if (x.builtIn) {
        if (!toolIds.contains(x.id.substring(5)) || x.url != null)
          throw const FormatException('Invalid tool.');
      } else if (x.url == null ||
          x.url!.length > 2048 ||
          !urls.add(urlKey(x.url!))) {
        throw const FormatException('That website is already in your library.');
      }
      if (x.image != null &&
          (x.image!.length > 40000 || base64Decode(x.image!).length > 30000)) {
        throw const FormatException('Use a smaller shortcut image.');
      }
    }
    if (!toolIds.every((id) => ids.contains('tool:$id')))
      throw const FormatException('Built-in tools must be retained.');
    if (utf8.encode(jsonEncode(toJson(owner))).length > 600000) {
      throw const FormatException(
          'Your library is full. Remove an unused image or link first.');
    }
  }

  factory PersonalLinkLibrary.fromJson(Map<String, dynamic> j, String owner) {
    if (j['schema'] != 1 || j['ownerId'] != owner)
      throw const FormatException('Library owner or version changed.');
    final result = PersonalLinkLibrary(
        revision: j['revision'] as int,
        categories: (j['categories'] as List).cast<String>().toList(),
        links: (j['links'] as List)
            .map((x) =>
                PersonalLink.fromJson(Map<String, dynamic>.from(x as Map)))
            .toList());
    result.validate(owner);
    return result;
  }
}
