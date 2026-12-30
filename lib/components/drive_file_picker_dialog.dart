import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:gradeflow/services/google_drive_service.dart';
import 'package:gradeflow/theme.dart';

class DriveFilePickerDialog extends StatefulWidget {
  const DriveFilePickerDialog({
    super.key,
    required this.driveService,
    required this.allowedExtensions,
    this.title = 'Browse Google Drive',
  });

  final GoogleDriveService driveService;
  final List<String> allowedExtensions;
  final String title;

  @override
  State<DriveFilePickerDialog> createState() => _DriveFilePickerDialogState();
}

enum _DriveBrowseMode { recent, myDrive, sharedDrives }

class _DriveFilePickerDialogState extends State<DriveFilePickerDialog> {
  bool _loading = true;
  String? _error;
  List<DriveFile> _files = const [];
  List<SharedDrive> _sharedDrives = const [];
  _DriveBrowseMode _mode = _DriveBrowseMode.recent;
  String? _activeDriveId;
  final TextEditingController _searchCtrl = TextEditingController();

  final List<_DriveFolder> _stack = [
    _DriveFolder(id: 'root', name: 'My Drive')
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matchesExtension(String name) {
    final lower = name.toLowerCase();
    for (final ext in widget.allowedExtensions) {
      final e = ext.toLowerCase();
      if (lower.endsWith('.$e')) return true;
    }
    return false;
  }

  bool _isGoogleSheet(DriveFile f) =>
      f.mimeType == GoogleDriveService.googleSheetMimeType;

  bool _isGoogleDoc(DriveFile f) =>
      f.mimeType == GoogleDriveService.googleDocMimeType;

  bool _allowsDocx() =>
      widget.allowedExtensions.any((e) => e.toLowerCase() == 'docx');

  bool _isFolder(DriveFile f) =>
      f.mimeType == GoogleDriveService.folderMimeType;

  _DriveFolder get _currentFolder => _stack.last;

  bool get _canGoUp => _stack.length > 1;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final q = _searchCtrl.text.trim();
      if (q.isEmpty &&
          _mode == _DriveBrowseMode.sharedDrives &&
          _activeDriveId == null) {
        final drives = await widget.driveService
            .listSharedDrives(interactiveAuth: false)
            .timeout(
              const Duration(seconds: 20),
              onTimeout: () => throw TimeoutException(
                'Shared Drives request timed out. Please refresh or sign in again.',
              ),
            );
        if (!mounted) return;
        setState(() {
          _sharedDrives = drives;
          _files = const [];
        });
        return;
      }

      final pending = q.isNotEmpty
          ? widget.driveService.searchFiles(q, interactiveAuth: false)
          : _mode == _DriveBrowseMode.recent
              ? widget.driveService
                  .listRecentFiles(pageSize: 80, interactiveAuth: false)
              : widget.driveService.listFolder(
                  folderId: _currentFolder.id,
                  driveId: _activeDriveId,
                  interactiveAuth: false,
                );
      final files = await pending.timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw TimeoutException(
          'Drive request timed out. Please refresh or sign in again.',
        ),
      );
      final filtered = files.where((f) {
        if (_isFolder(f)) return true;
        return _matchesExtension(f.name) ||
            _isGoogleSheet(f) ||
            (_allowsDocx() && _isGoogleDoc(f));
      }).toList();
      if (!mounted) return;
      setState(() {
        _files = filtered;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _signInAndReload() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // Trigger interactive sign-in from a user gesture.
      await widget.driveService
          .listRecentFiles(pageSize: 1, interactiveAuth: true);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    await _load();
  }

  void _openFolder(DriveFile folder) {
    _stack.add(_DriveFolder(id: folder.id, name: folder.name));
    if (_mode == _DriveBrowseMode.recent) _mode = _DriveBrowseMode.myDrive;
    _searchCtrl.clear();
    _load();
  }

  void _openSharedDrive(SharedDrive drive) {
    _activeDriveId = drive.id;
    _stack
      ..clear()
      ..add(_DriveFolder(id: drive.id, name: drive.name));
    _searchCtrl.clear();
    _load();
  }

  void _goUp() {
    if (_mode == _DriveBrowseMode.sharedDrives &&
        _activeDriveId != null &&
        _stack.length == 1) {
      setState(() => _activeDriveId = null);
      _load();
      return;
    }
    if (!_canGoUp) return;
    _stack.removeLast();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('yyyy-MM-dd HH:mm');
    final showingSharedRoots = _searchCtrl.text.trim().isEmpty &&
        _mode == _DriveBrowseMode.sharedDrives &&
        _activeDriveId == null;

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 560,
        height: 420,
        child: Column(
          children: [
            Row(children: [
              IconButton(
                tooltip: 'Up',
                onPressed: _loading ||
                        _searchCtrl.text.trim().isNotEmpty ||
                        _mode == _DriveBrowseMode.recent ||
                        (showingSharedRoots) ||
                        (!_canGoUp && _activeDriveId == null)
                    ? null
                    : _goUp,
                icon: const Icon(Icons.arrow_upward),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _searchCtrl.text.trim().isNotEmpty
                      ? 'Search results'
                      : _mode == _DriveBrowseMode.recent
                          ? 'Recent files (including shared drives)'
                          : showingSharedRoots
                              ? 'Shared Drives'
                              : _currentFolder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.titleSmall?.semiBold,
                ),
              ),
            ]),
            const SizedBox(height: AppSpacing.sm),
            SegmentedButton<_DriveBrowseMode>(
              segments: const [
                ButtonSegment<_DriveBrowseMode>(
                  value: _DriveBrowseMode.recent,
                  label: Text('Recent'),
                ),
                ButtonSegment<_DriveBrowseMode>(
                  value: _DriveBrowseMode.myDrive,
                  label: Text('My Drive'),
                ),
                ButtonSegment<_DriveBrowseMode>(
                  value: _DriveBrowseMode.sharedDrives,
                  label: Text('Shared Drives'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: _loading
                  ? null
                  : (s) {
                      setState(() {
                        _mode = s.first;
                        _activeDriveId = null;
                        _stack
                          ..clear()
                          ..add(const _DriveFolder(
                            id: 'root',
                            name: 'My Drive',
                          ));
                      });
                      _searchCtrl.clear();
                      _load();
                    },
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search files by name (works across shared drives)',
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          _load();
                        },
                      ),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _load(),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _error!.contains('not_signed_in')
                                  ? 'Sign in to browse Google Drive.'
                                  : 'Failed to load Drive files.',
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Expanded(
                                child: SingleChildScrollView(
                                    child: SelectableText(_error!))),
                            const SizedBox(height: AppSpacing.sm),
                            Row(children: [
                              FilledButton.icon(
                                onPressed: _signInAndReload,
                                icon: const Icon(Icons.login),
                                label: const Text('Sign in'),
                              ),
                            ]),
                          ],
                        )
                      : showingSharedRoots
                          ? (_sharedDrives.isEmpty
                              ? const Center(
                                  child: Text('No Shared Drives available for this account.'),
                                )
                              : ListView.separated(
                                  itemCount: _sharedDrives.length,
                                  separatorBuilder: (_, __) =>
                                      const Divider(height: 1),
                                  itemBuilder: (ctx, i) {
                                    final d = _sharedDrives[i];
                                    return ListTile(
                                      leading: const Icon(Icons.folder_shared_outlined),
                                      title: Text(
                                        d.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () => _openSharedDrive(d),
                                    );
                                  },
                                ))
                          : _files.isEmpty
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('No matching files found.',
                                    style: context.textStyles.titleSmall),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Looking for: ${widget.allowedExtensions.map((e) => '.$e').join(', ')}',
                                  style: context.textStyles.bodySmall,
                                ),
                                const SizedBox(height: AppSpacing.md),
                                const Expanded(
                                  child: Center(
                                    child: Text(
                                        'Try search, switch to Recent, or open folders.'),
                                  ),
                                ),
                              ],
                            )
                          : ListView.separated(
                              itemCount: _files.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (ctx, i) {
                                final f = _files[i];
                                final subtitleParts = <String>[];
                                if (_isFolder(f)) {
                                  subtitleParts.add('Folder');
                                } else if (_isGoogleSheet(f)) {
                                  subtitleParts.add('Google Sheet');
                                } else if (_isGoogleDoc(f)) {
                                  subtitleParts.add('Google Doc (.docx export)');
                                }
                                if (f.modifiedTime != null) {
                                  subtitleParts.add(
                                      'Modified ${df.format(f.modifiedTime!.toLocal())}');
                                }
                                if (!_isFolder(f) && f.size != null) {
                                  subtitleParts.add('${f.size} bytes');
                                }

                                return ListTile(
                                  leading: Icon(_isFolder(f)
                                      ? Icons.folder_outlined
                                      : _isGoogleSheet(f)
                                          ? Icons.grid_on_outlined
                                          : _isGoogleDoc(f)
                                              ? Icons.description_outlined
                                              : Icons.insert_drive_file_outlined),
                                  title: Text(f.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: subtitleParts.isEmpty
                                      ? null
                                      : Text(subtitleParts.join(' • '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                  onTap: () {
                                    if (_isFolder(f)) {
                                      _openFolder(f);
                                      return;
                                    }
                                    Navigator.pop(ctx, f);
                                  },
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : _load,
          child: const Text('Refresh'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _DriveFolder {
  final String id;
  final String name;
  const _DriveFolder({required this.id, required this.name});
}
