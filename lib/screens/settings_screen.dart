
import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final DatabaseReference settingsRef =
      FirebaseDatabase.instance.ref('settings');

  final TextEditingController minController =
      TextEditingController();

  final TextEditingController maxController =
      TextEditingController();

  final TextEditingController delayController =
      TextEditingController();

  final FocusNode minFocus = FocusNode();
  final FocusNode maxFocus = FocusNode();
  final FocusNode delayFocus = FocusNode();

  bool initialized = false;
  bool saving = false;

  @override
  void dispose() {
    minController.dispose();
    maxController.dispose();
    delayController.dispose();

    minFocus.dispose();
    maxFocus.dispose();
    delayFocus.dispose();

    super.dispose();
  }

  void loadSettings(Map<dynamic, dynamic> data) {
    if (!minFocus.hasFocus) {
      minController.text =
          (data['ultrasonicMinCm'] ?? 2).toString();
    }

    if (!maxFocus.hasFocus) {
      maxController.text =
          (data['ultrasonicMaxCm'] ?? 7).toString();
    }

    if (!delayFocus.hasFocus) {
      delayController.text =
          (data['gateCloseDelayMs'] ?? 2000).toString();
    }

    initialized = true;
  }

  Future<void> saveSettings() async {
    final minValue = double.tryParse(minController.text);
    final maxValue = double.tryParse(maxController.text);
    final delayValue = int.tryParse(delayController.text);

    if (minValue == null ||
        maxValue == null ||
        delayValue == null) {
      showMessage('Please enter valid numbers.');
      return;
    }

    if (minValue < 0 || maxValue <= minValue) {
      showMessage(
        'Maximum distance must be greater than minimum distance.',
      );
      return;
    }

    if (delayValue <= 0 || delayValue > 60000) {
      showMessage(
        'Gate delay must be between 1 and 60000 milliseconds.',
      );
      return;
    }

    setState(() {
      saving = true;
    });

    try {
      await settingsRef.update({
        'ultrasonicMinCm': minValue,
        'ultrasonicMaxCm': maxValue,
        'gateCloseDelayMs': delayValue,
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Settings saved successfully!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      showMessage('Failed to save settings: $error');
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
        });
      }
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Parking Settings'),
        centerTitle: true,
      ),

      body: StreamBuilder<DatabaseEvent>(
        stream: settingsRef.onValue,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Error loading settings.'),
            );
          }

          if (snapshot.connectionState ==
                  ConnectionState.waiting &&
              !initialized) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final rawData = snapshot.data?.snapshot.value;

          final data = rawData == null
              ? <dynamic, dynamic>{}
              : Map<dynamic, dynamic>.from(rawData as Map);

          loadSettings(data);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                const Text(
                  'Configure Parking System',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  'Change the system settings below. '
                  'Your changes will be saved to Firebase '
                  'and picked up by the ESP32.',
                ),

                const SizedBox(height: 25),

                const Text(
                  'Ultrasonic Detection Range',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 15),

                TextField(
                  controller: minController,
                  focusNode: minFocus,
                  keyboardType:
                      const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Minimum Distance (cm)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.arrow_downward),
                  ),
                ),

                const SizedBox(height: 15),

                TextField(
                  controller: maxController,
                  focusNode: maxFocus,
                  keyboardType:
                      const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Maximum Distance (cm)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.arrow_upward),
                  ),
                ),

                const SizedBox(height: 25),

                const Text(
                  'Gate Settings',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 15),

                TextField(
                  controller: delayController,
                  focusNode: delayFocus,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Gate Closing Delay (ms)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.timer),
                  ),
                ),

                const SizedBox(height: 25),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: saving ? null : saveSettings,
                    icon: saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.save),
                    label: Text(
                      saving ? 'Saving...' : 'Save Settings',
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
