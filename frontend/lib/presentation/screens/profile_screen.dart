import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';
import '../widgets/photo_crop_dialog.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const int _maxImageBytes = 2 * 1024 * 1024; // 2 MB

  final _formKey = GlobalKey<FormState>();
  final ImagePicker _picker = ImagePicker();

  bool _editing = false;
  late TextEditingController _businessCtrl;
  late TextEditingController _ownerCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _typeCtrl;
  late TextEditingController _categoryCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _emailCtrl;

  @override
  void initState() {
    super.initState();
    _syncControllers();
  }

  void _syncControllers() {
    final s = widget.workspace.settings;
    _businessCtrl = TextEditingController(text: s.businessName);
    _ownerCtrl = TextEditingController(text: s.ownerName);
    _phoneCtrl = TextEditingController(text: s.phone);
    _typeCtrl = TextEditingController(text: s.businessType);
    _categoryCtrl = TextEditingController(text: s.businessCategory);
    _addressCtrl = TextEditingController(text: s.businessAddress);
    _emailCtrl = TextEditingController(text: s.email);
  }

  @override
  void dispose() {
    _businessCtrl.dispose();
    _ownerCtrl.dispose();
    _phoneCtrl.dispose();
    _typeCtrl.dispose();
    _categoryCtrl.dispose();
    _addressCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _processPickedBytes(Uint8List bytes) async {
    if (bytes.lengthInBytes > _maxImageBytes) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image exceeds 2 MB limit. Please select a smaller photo.'),
        ),
      );
      return;
    }
    if (!mounted) return;
    final cropped = await showDialog<Uint8List>(
      context: context,
      builder: (_) => PhotoCropDialog(imageBytes: bytes),
    );
    if (cropped == null || !mounted) return;
    final encoded = base64Encode(cropped);
    await widget.workspace.updateSettings(
      widget.workspace.settings.copyWith(profilePhotoBase64: encoded),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profile photo saved.')),
    );
  }

  Future<void> _pickFromGallery() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        imageQuality: 85,
      );
      if (file == null) return;
      await _processPickedBytes(await file.readAsBytes());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gallery upload failed: $e')),
      );
    }
  }

  Future<void> _pickFromCamera() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1024,
        imageQuality: 85,
      );
      if (file == null) return;
      await _processPickedBytes(await file.readAsBytes());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Camera unavailable: $e')),
      );
    }
  }

  Future<void> _pickFromFiles() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final bytes = res.files.first.bytes;
      if (bytes == null) {
        throw Exception('Could not read file bytes.');
      }
      await _processPickedBytes(bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('File upload failed: $e')),
      );
    }
  }

  Future<void> _removePhoto() async {
    final ok = await confirmActionDialog(
      context,
      title: 'Remove Profile Photo?',
      message: 'Revert to the default merchant avatar?',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await widget.workspace.updateSettings(
      widget.workspace.settings.copyWith(profilePhotoBase64: ''),
    );
  }

  void _openPhotoOptions() {
    final hasPhoto = widget.workspace.settings.profilePhotoBase64.isNotEmpty;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Profile Photo',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Upload Photo from Gallery'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickFromGallery();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('Choose Photo from Files'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickFromFiles();
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take Photo using Camera'),
              onTap: () {
                Navigator.of(ctx).pop();
                _pickFromCamera();
              },
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: VyaPoraTheme.dangerRed),
                title: const Text(
                  'Remove Photo',
                  style: TextStyle(color: VyaPoraTheme.dangerRed),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _removePhoto();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.workspace.updateSettings(
      widget.workspace.settings.copyWith(
        businessName: _businessCtrl.text.trim(),
        ownerName: _ownerCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        businessType: _typeCtrl.text.trim(),
        businessCategory: _categoryCtrl.text.trim(),
        businessAddress: _addressCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
      ),
    );
    if (!mounted) return;
    setState(() => _editing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Business profile saved locally.')),
    );
  }

  void _cancelEdit() {
    final s = widget.workspace.settings;
    _businessCtrl.text = s.businessName;
    _ownerCtrl.text = s.ownerName;
    _phoneCtrl.text = s.phone;
    _typeCtrl.text = s.businessType;
    _categoryCtrl.text = s.businessCategory;
    _addressCtrl.text = s.businessAddress;
    _emailCtrl.text = s.email;
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final s = widget.workspace.settings;
    Uint8List? photoBytes;
    if (s.profilePhotoBase64.isNotEmpty) {
      try {
        photoBytes = base64Decode(s.profilePhotoBase64);
      } catch (_) {}
    }

    return ListView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      children: [
        SectionHeader(
          title: strings.t('profile_title'),
          subtitle: strings.t('profile_sub'),
          trailing: _editing
              ? null
              : FilledButton.icon(
                  onPressed: () => setState(() => _editing = true),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: Text(strings.t('edit')),
                ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    CircleAvatar(
                      radius: 54,
                      backgroundColor:
                          VyaPoraTheme.primaryNavy.withValues(alpha: 0.1),
                      backgroundImage:
                          photoBytes != null ? MemoryImage(photoBytes) : null,
                      child: photoBytes == null
                          ? Text(
                              s.ownerName.isNotEmpty
                                  ? s.ownerName[0].toUpperCase()
                                  : 'V',
                              style: const TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.w800,
                                color: VyaPoraTheme.primaryNavy,
                              ),
                            )
                          : null,
                    ),
                    Material(
                      color: VyaPoraTheme.accentTeal,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _openPhotoOptions,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(
                            Icons.camera_alt_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  s.ownerName,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  s.businessName,
                  style: const TextStyle(color: VyaPoraTheme.textMuted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _openPhotoOptions,
                      icon: const Icon(Icons.photo_camera_outlined, size: 16),
                      label: Text(
                        photoBytes == null ? 'Upload Photo' : 'Change Photo',
                      ),
                    ),
                    if (photoBytes != null)
                      TextButton(
                        onPressed: _removePhoto,
                        child: const Text('Remove Photo'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Business Information',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _businessCtrl,
                    enabled: _editing,
                    decoration: InputDecoration(labelText: strings.t('business_name')),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? strings.t('business_name') : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _ownerCtrl,
                    enabled: _editing,
                    decoration: InputDecoration(labelText: strings.t('owner_name')),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? strings.t('owner_name') : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _phoneCtrl,
                    enabled: _editing,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(labelText: strings.t('phone_number')),
                    validator: (v) => (v == null || v.trim().length < 7)
                        ? strings.t('phone_number')
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _typeCtrl,
                          enabled: _editing,
                          decoration:
                              InputDecoration(labelText: strings.t('business_type')),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _categoryCtrl,
                          enabled: _editing,
                          decoration: InputDecoration(
                            labelText: strings.t('business_category'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _addressCtrl,
                    enabled: _editing,
                    maxLines: 2,
                    decoration:
                        InputDecoration(labelText: strings.t('business_address')),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _emailCtrl,
                    enabled: _editing,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(labelText: strings.t('email_address')),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      if (!v.contains('@')) return strings.t('email_address');
                      return null;
                    },
                  ),
                  if (_editing) ...[
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: _cancelEdit,
                          child: Text(strings.t('cancel')),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          onPressed: _saveProfile,
                          child: Text(strings.t('save_changes')),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

