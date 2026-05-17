

content = open('lib/main.dart').read()

old = """            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(width: 16, height: 4, color: Colors.blue),
                const Text(' X   '),"""

new = """            SwitchListTile(
              title: const Text("Accelerometer mode"),
              subtitle: Text(_removeGravity ? "Without gravity (linear)" : "With gravity (raw 9.8)"),
              value: _removeGravity,
              onChanged: (v) {
                setState(() {
                  _removeGravity = v;
                  _historyX.clear();
                  _historyY.clear();
                  _historyZ.clear();
                  _historyMag.clear();
                });
                if (_isRecording) {
                  _accelSub?.cancel();
                  final stream = v
                      ? userAccelerometerEventStream()
                      : accelerometerEventStream();
                  _accelSub = stream.listen((dynamic event) async {
                    final t = DateTime.now().difference(_startTime!).inMilliseconds;
                    setState(() {
                      _accEventCount++;
                      _accX = event.x;
                      _accY = event.y;
                      _accZ = event.z;
                      _historyX.add(event.x);
                      _historyY.add(event.y);
                      _historyZ.add(event.z);
                      final double mag = sqrt(_accX * _accX + _accY * _accY + _accZ * _accZ);
                      _historyMag.add(mag);
                      if (_historyMag.length > _maxDataPoints) _historyMag.removeAt(0);
                      if (_historyX.length > _maxDataPoints) {
                        _historyX.removeAt(0);
                        _historyY.removeAt(0);
                        _historyZ.removeAt(0);
                      }
                    });
                    _detectOrientation();
                    _calculateBreathDepth();
                    await _updateBreathHaptics();
                    _csvLines.add("$t,${event.x},${event.y},${event.z},${_gyroX},${_gyroY},${_gyroZ}");
                  });
                }
              },
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(width: 16, height: 4, color: Colors.blue),
                const Text(' X   '),"""

if old in content:
    content = content.replace(old, new)
    open('lib/main.dart', 'w').write(content)
    print('SUCCESS')
else:
    print('NOT FOUND - pattern mismatch')
    # Show what's around that area
    idx = content.find("Container(width: 16, height: 4, color: Colors.blue)")
    print(repr(content[idx-100:idx+50]))