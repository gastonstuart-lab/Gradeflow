import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:gradeflow/components/home/teacher_home_presentation.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/models/personal_link_library.dart';
import 'package:gradeflow/repositories/personal_link_store.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/services/personal_link_controller.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
import 'personal_link_editor.dart';

class PersonalLinkShelf extends StatelessWidget {
  const PersonalLinkShelf({
    super.key,
    required this.actions,
    this.controller,
    this.compact = false,
  });
  final Map<String, VoidCallback?> actions;
  final PersonalLinkController? controller;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    if (controller != null)
      return _Shelf(
          controller: controller, actions: actions, compact: compact);
    final auth = context.watch<AuthService?>();
    final owner = auth?.currentUser?.userId;
    if (owner == null) return _Shelf(actions: actions, compact: compact);
    return _OwnedShelf(
        key: ValueKey('links:$owner'),
        owner: owner,
        auth: auth!,
        actions: actions,
        compact: compact);
  }
}

class _OwnedShelf extends StatefulWidget {
  const _OwnedShelf(
      {super.key,
      required this.owner,
      required this.auth,
      required this.actions,
      this.compact = false});
  final String owner;
  final AuthService auth;
  final Map<String, VoidCallback?> actions;
  final bool compact;
  @override
  State<_OwnedShelf> createState() => _OwnedShelfState();
}

class _OwnedShelfState extends State<_OwnedShelf> {
  PersonalLinkController? controller;
  @override
  void initState() {
    super.initState();
    if (FirebaseService.isAvailable ||
        GradeFlowExistingProjectPreview.syntheticOnly) {
      controller = PersonalLinkController(
          widget.owner,
          FirebaseService.isAvailable
              ? FirestorePersonalLinkStore()
              : LocalPersonalLinkStore(),
          isCurrent: () =>
              mounted && widget.auth.currentUser?.userId == widget.owner);
      unawaited(controller!.load());
    }
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Shelf(
      controller: controller,
      auth: widget.auth,
      actions: widget.actions,
      compact: widget.compact);
}

class _Shelf extends StatefulWidget {
  const _Shelf({
    this.controller,
    this.auth,
    required this.actions,
    this.compact = false,
  });
  final PersonalLinkController? controller;
  final AuthService? auth;
  final Map<String, VoidCallback?> actions;
  final bool compact;
  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  final scroll = ScrollController();
  bool editing = false, collapsed = false;
  String? selected;
  PersonalLinkLibrary get book =>
      widget.controller?.book ?? PersonalLinkLibrary.initial();
  List<PersonalLink> get pinned => book.links.where((x) => x.pinned).toList();
  bool get canEdit => widget.controller?.canEdit ?? false;
  bool get current =>
      widget.controller == null ||
      widget.controller!.isCurrent() && !widget.controller!.disposed;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> change(Future<bool> operation) async {
    final ok = await operation;
    if (!mounted || !current || !ok) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Links saved'),
        action: SnackBarAction(
            label: 'Undo',
            onPressed: () => unawaited(change(widget.controller!.undo())))));
  }

  Future<void> open(PersonalLink x) async {
    if (!current) return;
    if (x.builtIn) {
      widget.actions[x.id.substring(5)]?.call();
      return;
    }
    try {
      final ok = await launchUrl(PersonalLinkLibrary.website(x.url!),
          mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
      if (!ok) throw StateError('Could not open');
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Could not open this link. Check its address in Manage.')));
    }
  }

  Widget guarded(Widget child) {
    if (widget.auth == null) return child;
    return ListenableBuilder(
        listenable: widget.auth!,
        builder: (_, __) => current
            ? child
            : AlertDialog(title: const Text('Account changed'), actions: [
                TextButton(
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(),
                    child: const Text('Close'))
              ]));
  }

  Future<void> edit([PersonalLink? original]) async {
    if (!canEdit) return;
    final link = await showDialog<PersonalLink>(
        context: context,
        builder: (_) => guarded(PersonalLinkEditor(
            categories: [...book.categories],
            existingLinks: [...book.links],
            link: original)));
    if (link == null || !mounted || !current || !canEdit) return;
    await change(widget.controller!.change((b) {
      if (!b.categories.contains(link.category))
        b.categories.add(link.category);
      final i = b.links.indexWhere((x) => x.id == link.id);
      if (i < 0) {
        b.links.insert(0, link);
      } else {
        b.links[i] = link;
      }
    }));
  }

  Widget tile(PersonalLink x,
      {bool selecting = false, bool selected = false, VoidCallback? onSelect}) {
    final colors = Theme.of(context).colorScheme;
    final enabled = selecting
        ? canEdit
        : !x.builtIn || widget.actions[x.id.substring(5)] != null;
    return Tooltip(
        message: x.name,
        child: Semantics(
            selected: selecting ? selected : null,
            child: Material(
                color: selected
                    ? colors.primary.withValues(alpha: .12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: !enabled
                        ? null
                        : selecting
                            ? onSelect
                            : () => open(x),
                    onLongPress: canEdit && !selecting
                        ? () => setState(() {
                              editing = true;
                              this.selected = x.id;
                            })
                        : null,
                    child: Padding(
                        padding: EdgeInsets.symmetric(
                            vertical: widget.compact ? 4 : 8, horizontal: 4),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Opacity(
                              opacity: enabled ? 1 : .45,
                              child: PersonalLinkSymbol(x)),
                          SizedBox(height: widget.compact ? 5 : 8),
                          Text(x.name,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  height: 1.15,
                                  color: enabled
                                      ? colors.onSurface
                                      : colors.onSurfaceVariant))
                        ]))))));
  }

  void move(String id, int direction) {
    final items = pinned,
        i = items.indexWhere((x) => x.id == id),
        next = i + direction;
    if (i < 0 || next < 0 || next >= items.length) return;
    unawaited(change(widget.controller!
        .move(id, book.links.indexWhere((x) => x.id == items[next].id))));
  }

  void shiftScroll(int direction) {
    if (!scroll.hasClients) return;
    final target = (scroll.offset + direction * 240)
        .clamp(0.0, scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(target);
    } else {
      unawaited(scroll.animateTo(target,
          duration: const Duration(milliseconds: 220), curve: Curves.easeOut));
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return controller == null
        ? surface(context)
        : ListenableBuilder(
            listenable: controller, builder: (_, __) => surface(context));
  }

  Widget surface(BuildContext context) {
    final colors = Theme.of(context).colorScheme, c = widget.controller;
    final selectedLink =
        book.links.where((x) => x.id == selected && x.pinned).firstOrNull;
    final appearance = context.watch<TeacherAppearanceController?>();
    final style = appearance?.homeCardsStyle ?? 'original';
    final shelf = Container(
        padding: EdgeInsets.fromLTRB(
            16, widget.compact ? 8 : 10, 16, widget.compact ? 8 : 12),
        decoration: BoxDecoration(
            color: TeacherAppearanceController.surfaceFill(appearance, 'cards', colors.surface, style,
                dark: Theme.of(context).brightness == Brightness.dark),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.outlineVariant)),
        child: LayoutBuilder(
          builder: (context, cardConstraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          LayoutBuilder(
              builder: (context, size) => Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          const Text('Within reach',
                              style: TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w700)),
                          IconButton(
                              tooltip: collapsed
                                  ? 'Show shortcuts'
                                  : 'Collapse shortcuts for presentation',
                              visualDensity: VisualDensity.compact,
                              constraints: widget.compact
                                  ? const BoxConstraints.tightFor(
                                      width: 34, height: 34)
                                  : null,
                              padding: widget.compact
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.all(8),
                              onPressed: () {
                                setState(() => collapsed = !collapsed);
                                HomeShelfCollapseNotification(collapsed)
                                    .dispatch(context);
                              },
                              icon: Icon(
                                  collapsed
                                      ? Icons.expand_more
                                      : Icons.expand_less,
                                  size: 18))
                        ]),
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          TextButton(
                              style: widget.compact
                                  ? TextButton.styleFrom(
                                      minimumSize: const Size(0, 34),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 2),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    )
                                  : null,
                              onPressed: canEdit
                                  ? () => setState(() {
                                        editing = !editing;
                                        selected ??= pinned.firstOrNull?.id;
                                      })
                                  : null,
                              child: Text(editing ? 'Done' : 'Edit')),
                          IconButton(
                              tooltip: 'Add link',
                              constraints: widget.compact
                                  ? const BoxConstraints.tightFor(
                                      width: 34, height: 34)
                                  : null,
                              padding: widget.compact
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.all(8),
                              onPressed: canEdit ? () => edit() : null,
                              icon: const Icon(Icons.add_circle_outline,
                                  size: 24)),
                          IconButton(
                              tooltip: 'All links',
                              constraints: widget.compact
                                  ? const BoxConstraints.tightFor(
                                      width: 34, height: 34)
                                  : null,
                              padding: widget.compact
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.all(8),
                              onPressed: () => library(),
                              icon: const Icon(Icons.open_in_full, size: 19)),
                        ])
                      ])),
          if (c?.loading == true) const LinearProgressIndicator(minHeight: 2),
          if (c?.error != null)
            Row(children: [
              Expanded(
                  child: Text(c!.error!,
                      style: TextStyle(color: colors.error, fontSize: 12))),
              TextButton(
                  onPressed: c.busy ? null : () => c.load(),
                  child: const Text('Reload'))
            ]),
          if (c?.busy == true)
            const Text('Saving…', style: TextStyle(fontSize: 12)),
          if (!collapsed) ...[
            if (cardConstraints.hasBoundedHeight) const Spacer(),
            if (pinned.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                      'Pin a link from All links to keep it within reach.')),
            Row(children: [
              IconButton(
                  tooltip: 'Scroll shortcuts left',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => shiftScroll(-1),
                  icon: const Icon(Icons.chevron_left, size: 18)),
              Expanded(
                  child: SizedBox(
                      height: widget.compact ? 92 : 108,
                      child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context)
                              .copyWith(scrollbars: false),
                          child: ListView.separated(
                              key: const ValueKey('personal-link-strip'),
                              controller: scroll,
                              scrollDirection: Axis.horizontal,
                              itemCount: pinned.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, i) {
                                final x = pinned[i];
                                Widget item = SizedBox(
                                    width: 92,
                                    child: tile(x,
                                        selecting: editing,
                                        selected: selected == x.id && editing,
                                        onSelect: () =>
                                            setState(() => selected = x.id)));
                                if (editing && canEdit) {
                                  final baseItem = item;
                                  item = DragTarget<String>(
                                      onWillAcceptWithDetails: (d) =>
                                          d.data != x.id,
                                      onAcceptWithDetails: (d) {
                                        selected = d.data;
                                        unawaited(change(c!.move(
                                            d.data,
                                            book.links.indexWhere(
                                                (e) => e.id == x.id))));
                                      },
                                      builder: (_, candidates, __) => DecoratedBox(
                                          decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: candidates.isEmpty
                                                  ? null
                                                  : Border.all(
                                                      color: colors.primary)),
                                          child: LongPressDraggable<String>(
                                              data: x.id,
                                              delay: const Duration(
                                                  milliseconds: 160),
                                              feedback: Material(
                                                  elevation: 6,
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                  child: SizedBox(
                                                      width: 92,
                                                      child: tile(x))),
                                              childWhenDragging: Opacity(
                                                  opacity: .25,
                                                  child: baseItem),
                                              child: baseItem)));
                                }
                                return item;
                              })))),
              IconButton(
                  tooltip: 'Scroll shortcuts right',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => shiftScroll(1),
                  icon: const Icon(Icons.chevron_right, size: 18))
            ]),
            LayoutBuilder(builder: (context, size) {
              final needed = pinned.length * 100.0 > size.maxWidth - 64;
              if (!needed) return const SizedBox.shrink();
              return AnimatedBuilder(
                  animation: scroll,
                  builder: (context, _) {
                    final hasDims = scroll.positions.length == 1 &&
                        scroll.position.hasContentDimensions;
                    final rawMax =
                        hasDims ? scroll.position.maxScrollExtent : 0.0;
                    if (!rawMax.isFinite || rawMax <= 0.5) {
                      return const SizedBox.shrink();
                    }
                    final value = scroll.offset.clamp(0.0, rawMax).toDouble();
                    return SizedBox(
                        height: 14,
                        child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                                trackHeight: 2,
                                thumbShape: const _ScrollThumb(),
                                overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 8)),
                            child: Slider(
                                label: 'Scroll shortcuts',
                                min: 0,
                                max: rawMax,
                                value: value,
                                onChanged: (v) => scroll.jumpTo(v))));
                  });
            }),
            if (editing && selectedLink != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(selectedLink.name,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                        IconButton(
                            tooltip: 'Move left',
                            onPressed:
                                canEdit && pinned.first.id != selectedLink.id
                                    ? () => move(selectedLink.id, -1)
                                    : null,
                            icon: const Icon(Icons.chevron_left, size: 18)),
                        IconButton(
                            tooltip: 'Move right',
                            onPressed:
                                canEdit && pinned.last.id != selectedLink.id
                                    ? () => move(selectedLink.id, 1)
                                    : null,
                            icon: const Icon(Icons.chevron_right, size: 18)),
                        TextButton.icon(
                            onPressed: canEdit
                                ? () => change(c!.pin(selectedLink))
                                : null,
                            icon: const Icon(Icons.push_pin_outlined, size: 16),
                            label: const Text('Unpin')),
                      ])),
            if (cardConstraints.hasBoundedHeight) const Spacer(),
          ],
        ])),
      );
    return homeGlassSurface(style, BorderRadius.circular(22), shelf,
        blur: appearance?.surfaceBlur('cards') ?? 12);
  }

  Future<void> library() async {
    var managing = false, category = 'All';
    String? selectedId;
    final search = TextEditingController();
    final c = widget.controller;
    await showDialog<void>(
        context: context,
        builder: (dialogContext) =>
            guarded(StatefulBuilder(builder: (context, setDialog) {
              Widget content() {
                final text = search.text.toLowerCase();
                final filtered = book.links
                    .where((x) =>
                        (category == 'All' ||
                            (category == 'Pinned'
                                ? x.pinned
                                : x.category == category)) &&
                        '${x.name} ${x.url ?? ''} ${x.category}'
                            .toLowerCase()
                            .contains(text))
                    .toList();
                final item =
                    filtered.where((x) => x.id == selectedId).firstOrNull;
                return Dialog(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        const Text('Your link library',
                                            style: TextStyle(
                                                fontSize: 21,
                                                fontWeight: FontWeight.w700)),
                                        Wrap(
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              TextButton(
                                                  onPressed: canEdit
                                                      ? () => setDialog(() =>
                                                          managing = !managing)
                                                      : null,
                                                  child: Text(managing
                                                      ? 'Done'
                                                      : 'Manage')),
                                              IconButton(
                                                  tooltip: 'Manage categories',
                                                  onPressed: canEdit
                                                      ? () async {
                                                          await categories();
                                                          if (dialogContext
                                                              .mounted)
                                                            setDialog(() {
                                                              if (!book
                                                                  .categories
                                                                  .contains(
                                                                      category))
                                                                category =
                                                                    'All';
                                                            });
                                                        }
                                                      : null,
                                                  icon: const Icon(
                                                      Icons.folder_outlined)),
                                              IconButton(
                                                  tooltip: 'Add link',
                                                  onPressed: canEdit
                                                      ? () async {
                                                          await edit();
                                                          if (dialogContext
                                                              .mounted)
                                                            setDialog(() {});
                                                        }
                                                      : null,
                                                  icon: const Icon(Icons.add)),
                                              IconButton(
                                                  tooltip: 'Close library',
                                                  onPressed: () =>
                                                      Navigator.pop(
                                                          dialogContext),
                                                  icon: const Icon(Icons.close))
                                            ])
                                      ]),
                                  const SizedBox(height: 12),
                                  TextField(
                                      controller: search,
                                      decoration: const InputDecoration(
                                          prefixIcon: Icon(Icons.search),
                                          hintText: 'Find a tool or website…'),
                                      onChanged: (_) => setDialog(() {})),
                                  const SizedBox(height: 12),
                                  Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: SizedBox(
                                      width: 240,
                                      child: DropdownButton<String>(
                                      isExpanded: true,
                                      key: const ValueKey('link-library-filter'),
                                      value: category,
                                      menuMaxHeight: 360,
                                      items: [
                                        for (final cat in {
                                          'All',
                                          'Pinned',
                                          ...book.categories,
                                        })
                                          DropdownMenuItem(
                                            value: cat,
                                            child: Text(cat == 'All'
                                                ? 'All categories'
                                                : cat, overflow: TextOverflow.ellipsis),
                                          ),
                                      ],
                                      onChanged: (value) {
                                        if (value != null) {
                                          setDialog(() => category = value);
                                        }
                                      },
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Flexible(child: SingleChildScrollView(child:
                                      LayoutBuilder(builder: (context, bounds) {
                                    final columns = (bounds.maxWidth / 112)
                                        .floor()
                                        .clamp(2, 6);
                                    return Wrap(
                                        spacing: 8,
                                        runSpacing: 12,
                                        children: [
                                          for (final x in filtered)
                                            SizedBox(
                                                width: (bounds.maxWidth -
                                                        (columns - 1) * 8) /
                                                    columns,
                                                child: tile(x,
                                                    selecting: managing,
                                                    selected: managing &&
                                                        x.id == selectedId,
                                                    onSelect: () => setDialog(
                                                        () =>
                                                            selectedId = x.id)))
                                        ]);
                                  }))),
                                  if (filtered.isEmpty)
                                    const Padding(
                                        padding: EdgeInsets.all(20),
                                        child: Text(
                                            'No matching links. Try another search or category.')),
                                  if (managing) ...[
                                    const Divider(),
                                    Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                              item?.name ??
                                                  'Select a link to manage',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600)),
                                          if (item != null) ...[
                                            TextButton.icon(
                                                onPressed: canEdit
                                                    ? () => change(c!.pin(item))
                                                    : null,
                                                icon: const Icon(
                                                    Icons.push_pin_outlined,
                                                    size: 16),
                                                label: Text(item.pinned
                                                    ? 'Unpin from shelf'
                                                    : 'Pin to shelf')),
                                            if (!item.builtIn) ...[
                                              TextButton(
                                                  onPressed: canEdit
                                                      ? () async {
                                                          await edit(item);
                                                          if (dialogContext
                                                              .mounted)
                                                            setDialog(() {});
                                                        }
                                                      : null,
                                                  child:
                                                      const Text('Edit link')),
                                              TextButton(
                                                  onPressed: canEdit
                                                      ? () => change(
                                                          c!.remove(item))
                                                      : null,
                                                  child: const Text(
                                                      'Delete link')),
                                            ],
                                          ]
                                        ])
                                  ],
                                  if (c?.error != null)
                                    Text(c!.error!,
                                        style: TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error)),
                                  if (c?.error != null)
                                    TextButton(
                                        onPressed:
                                            c!.busy ? null : () => c.load(),
                                        child: const Text('Reload library')),
                                  if (c?.busy == true)
                                    const LinearProgressIndicator(minHeight: 2),
                                  const SizedBox(height: 10),
                                  Text('${filtered.length} links',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                ]))));
              }

              return c == null
                  ? content()
                  : ListenableBuilder(
                      listenable: c, builder: (_, __) => content());
            })));
    // The route exit animation may still reference its field controller.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    search.dispose();
  }

  Future<void> categories() async {
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => guarded(ListenableBuilder(
            listenable: widget.controller!,
            builder: (_, __) => AlertDialog(
                    title: const Text('Categories'),
                    content: SizedBox(
                        width: 380,
                        child: SingleChildScrollView(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              for (final cat in book.categories)
                                ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(cat),
                                    trailing: PopupMenuButton<String>(
                                        tooltip: 'Manage $cat',
                                        enabled: canEdit,
                                        onSelected: (action) async {
                                          if (action == 'rename') {
                                            final name =
                                                await categoryName(cat);
                                            if (name == null || !current)
                                              return;
                                            await change(
                                                widget.controller!.change((b) {
                                              final i =
                                                  b.categories.indexOf(cat);
                                              b.categories[i] = name;
                                              for (var k = 0;
                                                  k < b.links.length;
                                                  k++) {
                                                if (b.links[k].category == cat)
                                                  b.links[k] = b.links[k]
                                                      .copy(category: name);
                                              }
                                            }));
                                          } else if (action == 'remove') {
                                            await change(
                                                widget.controller!.change((b) {
                                              b.categories.remove(cat);
                                              for (var k = 0;
                                                  k < b.links.length;
                                                  k++) {
                                                if (b.links[k].category == cat)
                                                  b.links[k] = b.links[k].copy(
                                                      category:
                                                          'Uncategorised');
                                              }
                                            }));
                                          } else {
                                            await change(
                                                widget.controller!.change((b) {
                                              final i =
                                                      b.categories.indexOf(cat),
                                                  next = i +
                                                      (action == 'up' ? -1 : 1);
                                              if (next >= 0 &&
                                                  next < b.categories.length) {
                                                b.categories.removeAt(i);
                                                b.categories.insert(next, cat);
                                              }
                                            }));
                                          }
                                        },
                                        itemBuilder: (_) => [
                                              if (cat != 'Uncategorised')
                                                const PopupMenuItem(
                                                    value: 'rename',
                                                    child: Text('Rename')),
                                              const PopupMenuItem(
                                                  value: 'up',
                                                  child: Text('Move up')),
                                              const PopupMenuItem(
                                                  value: 'down',
                                                  child: Text('Move down')),
                                              if (cat != 'Uncategorised')
                                                const PopupMenuItem(
                                                    value: 'remove',
                                                    child: Text(
                                                        'Remove category · keep links')),
                                            ])),
                              TextButton.icon(
                                  onPressed: canEdit
                                      ? () async {
                                          final name = await categoryName(null);
                                          if (name != null && current)
                                            await change(widget.controller!
                                                .change((b) =>
                                                    b.categories.add(name)));
                                        }
                                      : null,
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add category')),
                              if (widget.controller!.error != null)
                                Text(widget.controller!.error!),
                            ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('Done'))
                    ]))));
  }

  Future<String?> categoryName(String? old) async {
    final field = TextEditingController(text: old);
    final form = GlobalKey<FormState>();
    final result = await showDialog<String>(
        context: context,
        builder: (ctx) => guarded(AlertDialog(
                title: Text(old == null ? 'Add category' : 'Rename category'),
                content: Form(
                    key: form,
                    child: TextFormField(
                        controller: field,
                        autofocus: true,
                        maxLength: 40,
                        decoration:
                            const InputDecoration(labelText: 'Category name'),
                        validator: (v) => v == null ||
                                v.trim().isEmpty ||
                                ['All', 'Pinned'].contains(v.trim()) ||
                                book.categories.any((x) =>
                                    x != old &&
                                    x.toLowerCase() == v.trim().toLowerCase())
                            ? 'Choose a unique category name.'
                            : null)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () {
                        if (form.currentState!.validate())
                          Navigator.pop(ctx, field.text.trim());
                      },
                      child: const Text('Save'))
                ])));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    field.dispose();
    return result;
  }
}

class _ScrollThumb extends SliderComponentShape {
  const _ScrollThumb();
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(30, 5);
  @override
  void paint(PaintingContext context, Offset center,
      {required Animation<double> activationAnimation,
      required Animation<double> enableAnimation,
      required bool isDiscrete,
      required TextPainter labelPainter,
      required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required TextDirection textDirection,
      required double value,
      required double textScaleFactor,
      required Size sizeWithOverflow}) {
    context.canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(center: center, width: 30, height: 4),
            const Radius.circular(3)),
        Paint()..color = sliderTheme.thumbColor ?? Colors.teal);
  }
}
