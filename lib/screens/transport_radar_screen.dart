import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../services/tracking_service.dart';

class TransportRadarScreen extends StatefulWidget {
  const TransportRadarScreen({super.key});
  @override
  State<TransportRadarScreen> createState() => _TransportRadarScreenState();
}

class _TransportRadarScreenState extends State<TransportRadarScreen> {
  final _service = TrackingService();
  TrackingBounds _bounds = const TrackingBounds(6, 68, 37.5, 98);
  Timer? _refresh, _debounce;
  List<TrackedVehicle> _flights = [], _ships = [];
  String? _flightError, _shipError, _shipStatus;
  TrackedVehicle? _selected;
  int _generation = 0;
  bool _loading = false, _auto = true;
  String _layer = 'Both';

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_auto && !_loading) _load();
    });
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final bounds = _bounds;
    if (mounted) setState(() => _loading = true);
    Future<void> fetch(bool ships) async {
      try {
        final result = await _service.fetch(bounds, ships: ships);
        if (!mounted || generation != _generation) return;
        setState(() {
          if (ships) {
            _ships = result.items;
            _shipStatus = result.status;
            _shipError = null;
          } else {
            _flights = result.items;
            _flightError = null;
          }
          if (_selected?.isShip == ships) {
            final matches = result.items.where((e) => e.id == _selected?.id);
            _selected = matches.isEmpty ? null : matches.first;
          }
        });
      } catch (e) {
        if (!mounted || generation != _generation) return;
        setState(() {
          if (ships) {
            _shipError = 'Ship feed unavailable';
            _ships = [];
          } else {
            _flightError = 'Flight feed unavailable';
            _flights = [];
          }
          if (_selected?.isShip == ships) _selected = null;
        });
      }
    }

    await Future.wait([fetch(false), fetch(true)]);
    if (mounted && generation == _generation) setState(() => _loading = false);
  }

  void _positionChanged(MapCamera camera, bool gesture) {
    if (!gesture) return;
    final b = camera.visibleBounds;
    final south = math.max(-85.0, b.south);
    final north = math.min(85.0, b.north);
    // Wraparound views cannot be represented by a single upstream bounding box.
    final west = b.west < b.east ? math.max(-180.0, b.west) : -180.0;
    final east = b.west < b.east ? math.min(180.0, b.east) : 180.0;
    if (south >= north || west >= east) return;
    _bounds = TrackingBounds(south, west, north, east);
    ++_generation;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), _load);
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _debounce?.cancel();
    _service.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = [
      if (_layer != 'Ships') ..._flights,
      if (_layer != 'Flights') ..._ships,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Flight & ship radar',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final layer in ['Both', 'Flights', 'Ships'])
                ChoiceChip(
                  label: Text(layer),
                  selected: _layer == layer,
                  onSelected: (_) => setState(() {
                    _layer = layer;
                    _selected = null;
                  }),
                ),
              FilterChip(
                label: const Text('Auto refresh'),
                selected: _auto,
                onSelected: (v) => setState(() => _auto = v),
              ),
              IconButton(
                tooltip: 'Refresh radar',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(
            'Flights: ${_flights.length} · Ships: ${_ships.length}'
            '${_flightError == null ? '' : ' · $_flightError'}'
            '${_shipError == null ? '' : ' · $_shipError'}'
            '${_shipStatus == 'unconfigured' ? ' · AIS key not configured' : ''}'
            '${_shipStatus == 'disconnected' ? ' · AIS disconnected' : ''}',
            textAlign: TextAlign.center,
          ),
        ),
        Expanded(
          child: FlutterMap(
            options: MapOptions(
              initialCenter: const LatLng(20, 80),
              initialZoom: 4,
              minZoom: 2,
              maxZoom: 18,
              onPositionChanged: _positionChanged,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.elly.home_automation',
              ),
              MarkerLayer(
                markers: [
                  for (final v in vehicles)
                    Marker(
                      point: LatLng(v.lat, v.lon),
                      width: 36,
                      height: 36,
                      child: Tooltip(
                        message: v.name,
                        child: InkWell(
                          onTap: () => setState(() => _selected = v),
                          child: Transform.rotate(
                            angle: (v.heading ?? 0) * math.pi / 180,
                            child: CircleAvatar(
                              backgroundColor: v.isShip
                                  ? Colors.teal
                                  : Colors.indigo,
                              child: Icon(
                                v.isShip ? Icons.directions_boat : Icons.flight,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
            ],
          ),
        ),
        if (_selected != null)
          Card(
            margin: const EdgeInsets.all(8),
            child: ListTile(
              leading: Icon(
                _selected!.isShip ? Icons.directions_boat : Icons.flight,
              ),
              title: Text(_selected!.name),
              subtitle: Text(_details(_selected!)),
              trailing: IconButton(
                tooltip: 'Close details',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _selected = null),
              ),
            ),
          ),
      ],
    );
  }

  String _details(TrackedVehicle v) {
    final parts = <String>[
      v.id,
      '${v.lat.toStringAsFixed(3)}, ${v.lon.toStringAsFixed(3)}',
    ];
    if (v.isShip && v.speedKnots != null) {
      parts.add('${v.speedKnots!.toStringAsFixed(1)} kn');
    }
    if (!v.isShip && v.speedMps != null) {
      parts.add('${(v.speedMps! * 3.6).round()} km/h');
    }
    if (!v.isShip && v.altitudeM != null) {
      parts.add('${v.altitudeM!.round()} m');
    }
    if (v.heading != null) parts.add('${v.heading!.round()}°');
    if (v.onGround) parts.add('On ground');
    return parts.join(' · ');
  }
}
