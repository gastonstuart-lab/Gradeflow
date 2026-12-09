import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:gradeflow/models/personal_link_library.dart';
import 'package:gradeflow/services/shortcut_image_dimensions.dart';

const linkIcons = <String, IconData>{
  'website': Icons.language,
  'link': Icons.link,
  'globe': Icons.public,
  'book': Icons.menu_book_outlined,
  'science': Icons.science_outlined,
  'music': Icons.music_note_outlined,
  'video': Icons.ondemand_video,
  'folder': Icons.folder_outlined,
  'school': Icons.school_outlined,
  'art': Icons.draw_outlined,
  'star': Icons.star_outline,
};

class PersonalLinkSymbol extends StatefulWidget {
  const PersonalLinkSymbol(this.link, {super.key});
  final PersonalLink link;

  @override
  State<PersonalLinkSymbol> createState() => _PersonalLinkSymbolState();
}

class _PersonalLinkSymbolState extends State<PersonalLinkSymbol> {
  MemoryImage? _customImage;

  void _updateImage() {
    final encoded = widget.link.image;
    _customImage = null;
    if (encoded == null) return;
    try {
      _customImage = MemoryImage(base64Decode(encoded));
    } on FormatException {
      // An old or malformed saved image should still show the default icon.
    }
  }

  @override
  void initState() {
    super.initState();
    _updateImage();
  }

  @override
  void didUpdateWidget(covariant PersonalLinkSymbol oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.link.image != widget.link.image) _updateImage();
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    final colors = Theme.of(context).colorScheme;
    final fallback = Icon(linkIcons[link.icon] ?? Icons.link,
        size: 22, color: colors.primary);
    Widget child = fallback;
    final customImage = _customImage;
    if (customImage != null) {
      child = Image(image: customImage,
          fit: link.fillImage ? BoxFit.cover : BoxFit.contain,
          width: 44,
          height: 44,
          errorBuilder: (_, __, ___) => fallback);
    } else if (link.image == null && link.icon == 'website' && link.url != null) {
      final uri = PersonalLinkLibrary.website(link.url!);
      child = Padding(
          padding: const EdgeInsets.all(9),
          child: Image.network('${uri.origin}/favicon.ico',
              width: 26,
              height: 26,
              webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
              errorBuilder: (_, __, ___) => fallback));
    }
    return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            color: colors.primary.withValues(alpha: .12),
            child: child));
  }
}

/// Decode only a bounded raster, then retain a small thumbnail rather than the source.
Future<String> shortcutThumbnail(List<int> input) async {
  if (input.length > 2 * 1024 * 1024)
    throw const FormatException('Choose an image under 2 MB.');
  final raster = Uint8List.fromList(input);
  final (width, height) = shortcutImageDimensions(raster);
  ui.Codec? codec;
  ui.Image? image;
  try {
    final scale = math.min(1.0, 96 / math.max(width, height));
    codec = await ui.instantiateImageCodec(raster,
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
        allowUpscaling: false);
    image = (await codec.getNextFrame()).image;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null || bytes.lengthInBytes > 30000)
      throw const FormatException('Choose a simpler or smaller image.');
    return base64Encode(bytes.buffer.asUint8List());
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

class PersonalLinkEditor extends StatefulWidget {
  const PersonalLinkEditor(
      {super.key,
      required this.categories,
      this.link,
      this.existingLinks = const []});
  final List<String> categories;
  final List<PersonalLink> existingLinks;
  final PersonalLink? link;
  @override
  State<PersonalLinkEditor> createState() => _PersonalLinkEditorState();
}

class _PersonalLinkEditorState extends State<PersonalLinkEditor> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, address;
  late String category, selectedIcon;
  late List<String> options;
  String? image, error;
  PersonalLink? duplicate;
  bool fill = false, pinned = true, reading = false;
  @override
  void initState() {
    super.initState();
    final x = widget.link;
    options = [...widget.categories];
    if (options.isEmpty) options.add('Uncategorised');
    name = TextEditingController(text: x?.name);
    address = TextEditingController(text: x?.url);
    category = options.contains(x?.category)
        ? x!.category
        : options.contains('My links')
            ? 'My links'
            : options.contains('Uncategorised')
                ? 'Uncategorised'
                : options.first;
    selectedIcon = x?.icon ?? 'website';
    image = x?.image;
    fill = x?.fillImage ?? false;
    pinned = x?.pinned ?? true;
  }

  @override
  void dispose() {
    name.dispose();
    address.dispose();
    super.dispose();
  }

  Future<void> pickImage() async {
    setState(() {
      reading = true;
      error = null;
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
          withData: true);
      if (picked == null) return;
      final file = picked.files.single;
      if (file.size > 2 * 1024 * 1024 || file.bytes == null)
        throw const FormatException('Choose an image under 2 MB.');
      final result = await shortcutThumbnail(file.bytes!);
      if (mounted) setState(() => image = result);
    } catch (_) {
      if (mounted)
        setState(() => error =
            'Could not read this image. Choose a PNG, JPG or WebP under 2 MB.');
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(widget.link == null ? 'Add link' : 'Edit link'),
          content: SizedBox(
              width: 410,
              child: SingleChildScrollView(
                  child: Form(
                      key: form,
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              PersonalLinkSymbol(PersonalLink(
                                  id: 'preview',
                                  name: name.text,
                                  category: category,
                                  image: image,
                                  icon: selectedIcon,
                                  fillImage: fill)),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Text(
                                      name.text.isEmpty
                                          ? 'Your shortcut'
                                          : name.text,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis))
                            ]),
                            const SizedBox(height: 16),
                            TextFormField(
                                controller: address,
                                decoration: const InputDecoration(
                                    labelText: 'Website address',
                                    hintText: 'www.example.com'),
                                keyboardType: TextInputType.url,
                                maxLength: 2048,
                                validator: (value) {
                                  try {
                                    PersonalLinkLibrary.websiteInput(value ?? '');
                                    return null;
                                  } catch (_) {
                                    return 'Enter a valid website address, such as www.example.com.';
                                  }
                                }),
                            TextFormField(
                                controller: name,
                                decoration:
                                    const InputDecoration(labelText: 'Name'),
                                maxLength: 48,
                                onChanged: (_) => setState(() {}),
                                validator: (v) => v == null || v.trim().isEmpty
                                    ? 'Enter a name.'
                                    : null),
                            DropdownButtonFormField<String>(
                                initialValue: category,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                    labelText: 'Category'),
                                items: [
                                  ...options.map((c) => DropdownMenuItem(
                                      value: c, child: Text(c))),
                                  const DropdownMenuItem(
                                      value: '__new',
                                      child: Text('+ New category…'))
                                ],
                                onChanged: (v) async {
                                  if (v != '__new') {
                                    setState(() => category = v!);
                                    return;
                                  }
                                  final field = TextEditingController();
                                  final key = GlobalKey<FormState>();
                                  final result = await showDialog<String>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                              title: const Text('New category'),
                                              content: Form(
                                                  key: key,
                                                  child: TextFormField(
                                                      controller: field,
                                                      maxLength: 40,
                                                      autofocus: true,
                                                      decoration:
                                                          const InputDecoration(
                                                              labelText:
                                                                  'Category name'),
                                                      validator: (s) => s ==
                                                                  null ||
                                                              s
                                                                  .trim()
                                                                  .isEmpty ||
                                                              [
                                                                'all',
                                                                'pinned'
                                                              ].contains(s
                                                                  .trim()
                                                                  .toLowerCase()) ||
                                                              options.any((c) =>
                                                                  c.toLowerCase() ==
                                                                  s
                                                                      .trim()
                                                                      .toLowerCase())
                                                          ? 'Choose a unique category name.'
                                                          : null)),
                                              actions: [
                                                TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(ctx),
                                                    child:
                                                        const Text('Cancel')),
                                                FilledButton(
                                                    onPressed: () {
                                                      if (key.currentState!
                                                          .validate())
                                                        Navigator.pop(ctx,
                                                            field.text.trim());
                                                    },
                                                    child: const Text('Create'))
                                              ]));
                                  if (mounted && result != null)
                                    setState(() {
                                      options.add(result);
                                      category = result;
                                    });
                                  await Future<void>.delayed(
                                      const Duration(milliseconds: 300));
                                  field.dispose();
                                }),
                            const SizedBox(height: 16),
                            const Text('Choose an icon'),
                            const SizedBox(height: 8),
                            Wrap(spacing: 4, runSpacing: 4, children: [
                              for (final e in linkIcons.entries)
                                IconButton(
                                    tooltip: e.key == 'website'
                                        ? 'Website icon (with fallback)'
                                        : e.key,
                                    isSelected:
                                        image == null && selectedIcon == e.key,
                                    onPressed: () => setState(() {
                                          selectedIcon = e.key;
                                          image = null;
                                        }),
                                    icon: Icon(e.value))
                            ]),
                            const SizedBox(height: 8),
                            TextButton.icon(
                                onPressed: reading ? null : pickImage,
                                icon: const Icon(
                                    Icons.add_photo_alternate_outlined),
                                label: Text(reading
                                    ? 'Preparing image…'
                                    : 'Use my own image')),
                            if (image != null) ...[
                              SegmentedButton<bool>(
                                  segments: const [
                                    ButtonSegment(
                                        value: false, label: Text('Fit image')),
                                    ButtonSegment(
                                        value: true, label: Text('Fill square'))
                                  ],
                                  selected: {
                                    fill
                                  },
                                  onSelectionChanged: (v) =>
                                      setState(() => fill = v.single)),
                              TextButton(
                                  onPressed: () => setState(() => image = null),
                                  child: const Text('Remove image')),
                            ],
                            if (error != null)
                              Text(error!,
                                  style: TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.error)),
                            if (duplicate != null)
                              TextButton.icon(
                                  onPressed: () => Navigator.pop(
                                      context, duplicate!.copy(pinned: true)),
                                  icon: const Icon(Icons.push_pin_outlined),
                                  label:
                                      Text('Pin existing ${duplicate!.name}')),
                            CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Pin to my shelf'),
                                value: pinned,
                                onChanged: (v) => setState(() => pinned = v!)),
                          ])))),
          actions: [
            TextButton(
                onPressed: reading ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: reading
                    ? null
                    : () {
                        if (!form.currentState!.validate()) return;
                        final url = PersonalLinkLibrary.websiteInput(address.text).toString();
                        final key = PersonalLinkLibrary.urlKey(url);
                        final existing = widget.existingLinks
                            .where((x) =>
                                x.id != widget.link?.id &&
                                x.url != null &&
                                PersonalLinkLibrary.urlKey(x.url!) == key)
                            .firstOrNull;
                        if (existing != null) {
                          setState(() {
                            duplicate = existing;
                            error =
                                'This website is already saved as ${existing.name}. You can pin that link instead.';
                          });
                          return;
                        }
                        Navigator.pop(
                            context,
                            PersonalLink(
                                id: widget.link?.id ?? const Uuid().v4(),
                                name: name.text.trim(),
                                url: url,
                                category: category,
                                icon: selectedIcon,
                                image: image,
                                fillImage: fill,
                                pinned: pinned));
                      },
                child: Text(widget.link == null ? 'Add link' : 'Save changes'))
          ]);
}
