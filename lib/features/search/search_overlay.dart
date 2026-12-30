import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/online/online_place_search.dart';
import '../../core/storage/database_manager.dart';

class SearchOverlay extends StatefulWidget {
  final Function(LatLng location, String name) onSearchResultSelected;
  final String geocoderBaseUrl;

  const SearchOverlay({
    super.key,
    required this.onSearchResultSelected,
    required this.geocoderBaseUrl,
  });

  @override
  State<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends State<SearchOverlay> {
  final TextEditingController _controller = TextEditingController();
  final DatabaseManager _dbManager = DatabaseManager();
  final OnlinePlaceSearch _onlinePlaceSearch = OnlinePlaceSearch();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;
  bool _onlineResults = false;
  String? _searchError;
  int _searchGeneration = 0;

  void _onQueryChanged(String _) {
    ++_searchGeneration;
    setState(() {
      _searchResults = [];
      _onlineResults = false;
      _searchError = null;
      _isSearching = false;
    });
  }

  Future<void> _submitQuery(String query) async {
    final normalizedQuery = query.trim();
    if (normalizedQuery.length < 2) return;
    final generation = ++_searchGeneration;
    setState(() {
      _searchResults = [];
      _onlineResults = false;
      _searchError = null;
      _isSearching = true;
    });

    try {
      final localResults = await _dbManager.searchPois(normalizedQuery);
      if (!mounted || generation != _searchGeneration) return;
      if (localResults.isNotEmpty) {
        setState(() {
          _searchResults = localResults;
          _isSearching = false;
        });
        return;
      }

      final remoteResults = await _onlinePlaceSearch.search(
        query: normalizedQuery,
        baseUrl: widget.geocoderBaseUrl,
      );
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searchResults = remoteResults;
        _onlineResults = true;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searchError = 'Place search is unavailable. Try again later.';
        _isSearching = false;
      });
    }
  }

  void _selectResult(Map<String, dynamic> place) {
    final lat = (place['latitude'] as num).toDouble();
    final lng = (place['longitude'] as num).toDouble();
    final name = place['name'] as String;
    widget.onSearchResultSelected(LatLng(lat, lng), name);
    _controller.clear();
    ++_searchGeneration;
    setState(() {
      _searchResults = [];
      _onlineResults = false;
      _searchError = null;
      _isSearching = false;
    });
    FocusScope.of(context).unfocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          elevation: 7,
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          child: Column(
            children: [
              TextField(
                controller: _controller,
                onChanged: _onQueryChanged,
                onSubmitted: _submitQuery,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search places or addresses',
                  hintStyle: TextStyle(color: Colors.grey.shade600),
                  prefixIcon: IconButton(
                    tooltip: 'Search',
                    icon: const Icon(Icons.search, color: Colors.black87),
                    onPressed: () => _submitQuery(_controller.text),
                  ),
                  suffixIcon: _controller.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _controller.clear();
                            _onQueryChanged('');
                          },
                        ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              if (_isSearching) const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
        if (_searchResults.isNotEmpty)
          Card(
            elevation: 7,
            margin: const EdgeInsets.only(top: 6),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _searchResults.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final place = _searchResults[index];
                  return ListTile(
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(
                      place['name'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      (place['display_name'] as String?) ??
                          '${(place['latitude'] as num).toStringAsFixed(4)}, '
                              '${(place['longitude'] as num).toStringAsFixed(4)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _selectResult(place),
                  );
                },
              ),
            ),
          ),
        if (_searchError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _searchError!,
                style: const TextStyle(color: Colors.black87, fontSize: 12),
              ),
            ),
          ),
        if (_onlineResults)
          const Padding(
            padding: EdgeInsets.only(top: 4, right: 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Search results © OpenStreetMap contributors',
                style: TextStyle(fontSize: 10, color: Colors.black87),
              ),
            ),
          ),
      ],
    );
  }
}
