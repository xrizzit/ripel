import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';

void main() {
  runApp(const RipelApp());
}

class RipelApp extends StatelessWidget {
  const RipelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ripel V2V App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.black,
        primaryColor: Colors.greenAccent,
      ),
      home: const DriverLoginScreen(),
    );
  }
}

// ------------------- DRIVER LOGIN SCREEN -------------------

class DriverLoginScreen extends StatefulWidget {
  const DriverLoginScreen({super.key});

  @override
  State<DriverLoginScreen> createState() => _DriverLoginScreenState();
}

class _DriverLoginScreenState extends State<DriverLoginScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _vehicleController = TextEditingController();
  bool _isLoading = false;

  Future<void> _startDriving() async {
    final name = _nameController.text.trim();
    final model = _vehicleController.text.trim();
    
    if (name.isEmpty || model.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your name and vehicle.')),
      );
      return;
    }

    setState(() => _isLoading = true);
    
    try {
      final response = await http.post(
        Uri.parse('http://172.30.236.156:8000/sessions'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'driver_name': name,
          'vehicle_model': model,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final sessionId = data['session_id'];
        
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => MapRadarScreen(sessionId: sessionId),
          ),
        );
      } else {
        throw Exception("Server Error");
      }
    } catch(e) {
      print("Login failed: $e");
      if (!mounted) return;
      // Fallback for local testing without server
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => MapRadarScreen(sessionId: "fallback_${Random().nextInt(1000)}"),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
          )
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32.0),
            child: Container(
              padding: const EdgeInsets.all(32.0),
              constraints: const BoxConstraints(maxWidth: 400),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.5),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.greenAccent.withOpacity(0.3), width: 1),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 20, spreadRadius: 5)
                ]
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.radar, size: 80, color: Colors.greenAccent),
                  const SizedBox(height: 20),
                  const Text(
                    "RIPEL V2V",
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 4.0,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    "Connect your vehicle to the proximity grid.",
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                  const SizedBox(height: 40),
                  
                  // Name Input
                  TextField(
                    controller: _nameController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: "Driver Name",
                      labelStyle: const TextStyle(color: Colors.greenAccent),
                      prefixIcon: const Icon(Icons.person_outline, color: Colors.greenAccent),
                      filled: true,
                      fillColor: Colors.black45,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Vehicle Input
                  TextField(
                    controller: _vehicleController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: "Vehicle Model (e.g. Tesla Model 3)",
                      labelStyle: const TextStyle(color: Colors.greenAccent),
                      prefixIcon: const Icon(Icons.directions_car_outlined, color: Colors.greenAccent),
                      filled: true,
                      fillColor: Colors.black45,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 40),
                  
                  // Submit Button
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _startDriving,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.greenAccent.shade700,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 10,
                        shadowColor: Colors.greenAccent.withOpacity(0.5),
                      ),
                      child: _isLoading 
                        ? const CircularProgressIndicator(color: Colors.black)
                        : const Text(
                            "BEGIN DRIVING",
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 2.0),
                          ),
                    ),
                  )
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------- MAP RADAR SCREEN -------------------

class MapRadarScreen extends StatefulWidget {
  final String sessionId;
  const MapRadarScreen({super.key, required this.sessionId});

  @override
  State<MapRadarScreen> createState() => _MapRadarScreenState();
}

class _MapRadarScreenState extends State<MapRadarScreen> with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  WebSocketChannel? _channel;
  bool _isDanger = false;
  double _distance = 0.0;
  String _targetId = "";
  
  double _lat = 37.7749;
  double _lon = -122.4194;
  double _speed = 25.0; // Simulated ~90 km/h (m/s)
  double _heading = 90.0; // East heading default
  Timer? _fakeGpsTimer;
  
  List<dynamic> _nearbyVehicles = [];
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat();

    _initLocation().then((_) {
      _connectWebSocket();
    });
  }

  Future<void> _initLocation() async {
    bool useFallback = false;
    
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        useFallback = true;
      } else {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
          useFallback = true;
        } else {
          Position position = await Geolocator.getCurrentPosition(timeLimit: const Duration(seconds: 4));
          _lat = position.latitude;
          _lon = position.longitude;
          _speed = position.speed;
          _heading = position.heading;
        }
      }
    } catch(e) { 
      useFallback = true;
    }

    if (useFallback) {
      try {
        final ipRes = await http.get(Uri.parse('https://ipapi.co/json/'));
        if (ipRes.statusCode == 200) {
          final ipData = jsonDecode(ipRes.body);
          _lat = ipData['latitude'];
          _lon = ipData['longitude'];
        }
      } catch(_) {}
    }

    // Force the map to pan to the true location once loaded!
    if (mounted) {
      _mapController.move(LatLng(_lat, _lon), 16.0);
      setState(() {});
    }
  }

  void _connectWebSocket() {
    _channel = WebSocketChannel.connect(
      Uri.parse('ws://172.30.236.156:8000/ws/${widget.sessionId}'),
    );

    _channel!.stream.listen((message) {
      final data = jsonDecode(message);
      
      setState(() {
        _nearbyVehicles = data['nearby'] ?? [];
        if (data['status'] == 'DANGER') {
          _isDanger = true;
          _distance = (data['distance_km'] ?? 0.0).toDouble();
          _targetId = data['target'] ?? '';
        } else {
          _isDanger = false;
        }
      });
    }, onError: (error) {
      print("WebSocket Error: $error");
    });

    _fakeGpsTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
       // Mock driving (drifting slightly East/West if testing locally)
       _lat += (_speed * cos(pi * _heading / 180.0)) * 0.000008; 
       _lon += (_speed * sin(pi * _heading / 180.0)) * 0.000010; 

       _channel!.sink.add(jsonEncode({
         'lat': _lat, 
         'lon': _lon,
         'speed': _speed,
         'heading': _heading
       }));
    });
  }

  @override
  void dispose() {
    _channel?.sink.close();
    _fakeGpsTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // 1. Live Map Layer
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: LatLng(_lat, _lon),
              initialZoom: 16.0,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.ripel.v2v',
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: LatLng(_lat, _lon),
                    width: 40, height: 40,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blueAccent.withOpacity(0.8),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2)
                      ),
                      child: const Center(child: Icon(Icons.navigation, color: Colors.white, size: 20)),
                    ),
                  ),
                  ..._nearbyVehicles.map((car) {
                    final speedKmh = ((car['speed'] ?? 0.0) * 3.6).toStringAsFixed(0);
                    final distM = ((car['dist'] ?? 0.0) * 1000).toStringAsFixed(0);
                    final driverName = car['driver_name'] ?? 'Unknown';
                    final vehicleModel = car['vehicle_model'] ?? 'Vehicle';
                    
                    return Marker(
                      point: LatLng(car['lat'], car['lon']),
                      width: 120, height: 90,
                      alignment: Alignment.topCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 24, height: 24,
                            decoration: BoxDecoration(
                              color: Colors.redAccent,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                              boxShadow: [
                                BoxShadow(color: Colors.redAccent.withOpacity(0.5), blurRadius: 10, spreadRadius: 2)
                              ]
                            ),
                          ),
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.85),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white24, width: 1)
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  "$driverName\n($vehicleModel)",
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.greenAccent, 
                                    fontSize: 10, 
                                    fontWeight: FontWeight.bold,
                                    height: 1.1
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  "$speedKmh km/h • $distM m",
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white, 
                                    fontSize: 10, 
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          )
                        ],
                      ),
                    );
                  }).toList(),
                ],
              ),
            ],
          ),

          // 2. Radar UI Overlay (Dark Map Tint)
          IgnorePointer(
            child: Container(
              color: Colors.black.withOpacity(0.65), 
              child: _buildRadarUI(),
            ),
          ),
          
          // 3. Floating Danger Banner HUD
          if (_isDanger) ...[
            Positioned(
              top: 60,
              left: 20,
              right: 20,
              child: _buildDangerBanner(),
            )
          ],
          
          // 4. Back Arrow
          Positioned(
             top: 40,
             left: 20,
             child: IconButton(
                icon: const Icon(Icons.arrow_back_ios, color: Colors.white),
                onPressed: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => const DriverLoginScreen())
                ),
             ),
          )
        ],
      ),
    );
  }

  Widget _buildDangerBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 15),
      decoration: BoxDecoration(
        color: Colors.redAccent.shade700.withOpacity(0.9),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.redAccent.withOpacity(0.6),
            blurRadius: 30,
            spreadRadius: 5,
          )
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.white, size: 35),
              SizedBox(width: 10),
              Text(
                "SLOW DOWN",
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 2.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            "Collision Warning Envelope Breached\nTarget: $_targetId\nDistance: ${_distance.toStringAsFixed(3)} km",
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: Colors.white,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRadarUI() {
    return Stack(
      key: const ValueKey("radar"),
      alignment: Alignment.center,
      children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return CustomPaint(
                painter: RadarPainter(_pulseController.value, _isDanger ? Colors.redAccent.shade400 : Colors.greenAccent),
                size: const Size(double.infinity, double.infinity),
              );
            },
          ),
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: _isDanger ? Colors.redAccent : Colors.greenAccent,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: _isDanger ? Colors.redAccent : Colors.greenAccent,
                  blurRadius: 10,
                  spreadRadius: 2,
                )
              ]
            ),
          ),
          Positioned(
            bottom: 40,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                "SESSION ID: ${widget.sessionId.substring(0, min(8, widget.sessionId.length))}",
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class RadarPainter extends CustomPainter {
  final double progress;
  final Color tint;

  RadarPainter(this.progress, this.tint);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = min(size.width, size.height) / 2.5; 

    final gridPaint = Paint()
      ..color = tint.withOpacity(0.2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
      
    canvas.drawCircle(center, maxRadius * 0.33, gridPaint);
    canvas.drawCircle(center, maxRadius * 0.66, gridPaint);
    canvas.drawCircle(center, maxRadius, gridPaint);

    final pulsePaint = Paint()
      ..color = tint.withOpacity(1.0 - progress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;

    canvas.drawCircle(center, maxRadius * progress, pulsePaint);
  }

  @override
  bool shouldRepaint(covariant RadarPainter oldDelegate) => true;
}
