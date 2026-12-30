import 'package:flutter/material.dart';

import '../../core/online/online_services_settings.dart';

class OnlineServicesSheet extends StatefulWidget {
  const OnlineServicesSheet({super.key, required this.settings});

  final OnlineServicesSettings settings;

  @override
  State<OnlineServicesSheet> createState() => _OnlineServicesSheetState();
}

class _OnlineServicesSheetState extends State<OnlineServicesSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _tilesController;
  late final TextEditingController _attributionController;
  late final TextEditingController _searchController;
  late final TextEditingController _routingController;

  @override
  void initState() {
    super.initState();
    _tilesController = TextEditingController(
      text: widget.settings.tileUrlTemplate,
    );
    _attributionController = TextEditingController(
      text: widget.settings.tileAttribution,
    );
    _searchController = TextEditingController(
      text: widget.settings.geocoderBaseUrl,
    );
    _routingController = TextEditingController(
      text: widget.settings.routingBaseUrl,
    );
  }

  @override
  void dispose() {
    _tilesController.dispose();
    _attributionController.dispose();
    _searchController.dispose();
    _routingController.dispose();
    super.dispose();
  }

  String? _validateTiles(String? value) {
    if (value == null ||
        !OnlineServicesSettings.isSecureTileTemplate(value.trim())) {
      return 'Use an HTTPS tile template with {z}, {x}, and {y}.';
    }
    return null;
  }

  String? _validateBaseUrl(String? value) {
    if (value == null ||
        !OnlineServicesSettings.isSecureBaseUrl(value.trim())) {
      return 'Enter a secure HTTPS service base URL.';
    }
    return null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      OnlineServicesSettings(
        tileUrlTemplate: _tilesController.text.trim(),
        tileAttribution: _attributionController.text.trim(),
        geocoderBaseUrl: _searchController.text.trim(),
        routingBaseUrl: _routingController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Online map services',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Change providers here without updating the app. Use services whose terms allow your intended usage.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _tilesController,
                  decoration: const InputDecoration(
                    labelText: 'Map tile URL template',
                    helperText: 'HTTPS URL with {z}, {x}, and {y} placeholders',
                  ),
                  keyboardType: TextInputType.url,
                  validator: _validateTiles,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _attributionController,
                  decoration: const InputDecoration(
                    labelText: 'Map attribution',
                    helperText: 'Show the credit required by the selected tile provider.',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Attribution is required.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    labelText: 'Place search service',
                    helperText:
                        'HTTPS base URL; Nominatim-compatible /search API',
                  ),
                  keyboardType: TextInputType.url,
                  validator: _validateBaseUrl,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _routingController,
                  decoration: const InputDecoration(
                    labelText: 'Routing service',
                    helperText: 'HTTPS Valhalla-compatible base URL. Contact FOSSGIS before publishing an app that uses its public demo.',
                  ),
                  keyboardType: TextInputType.url,
                  validator: _validateBaseUrl,
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _save,
                  child: const Text('Save services'),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context)
                          .pop(OnlineServicesSettings.defaults),
                  child: const Text('Restore default services'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
