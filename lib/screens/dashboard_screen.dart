
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'settings_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  // Send gate commands to Firebase
  Future<void> sendGateCommand(String command) async {
    debugPrint('$command button pressed');

    try {
      await FirebaseDatabase.instance
          .ref('control/gate')
          .set(command);

      debugPrint('$command command written successfully');
    } catch (error) {
      debugPrint('FIREBASE WRITE ERROR: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final deviceRef = FirebaseDatabase.instance.ref('device');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Parking'),
        centerTitle: true,
        actions: [
          // Settings Button
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SettingsScreen(),
                ),
              );
            },
          ),

          // Logout Button
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
            },
          ),
        ],
      ),

      body: StreamBuilder<DatabaseEvent>(
        stream: deviceRef.onValue,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            debugPrint('FIREBASE READ ERROR: ${snapshot.error}');

            return const Center(
              child: Text('Error loading parking data'),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final data = snapshot.data?.snapshot.value;

          debugPrint('Firebase device data: $data');

          if (data == null) {
            debugPrint('WARNING: Firebase device data is NULL');

            return const Center(
              child: Text('No device data found in Firebase.'),
            );
          }

          final device = Map<dynamic, dynamic>.from(data as Map);

          final slots = device['slots'] == null
              ? <dynamic, dynamic>{}
              : Map<dynamic, dynamic>.from(
                  device['slots'] as Map,
                );

          final slotNames = ['slot1', 'slot2', 'slot3'];

          int occupiedCount = 0;

          for (final name in slotNames) {
            final slot = slots[name];

            if (slot != null && slot['occupied'] == true) {
              occupiedCount++;
            }
          }

          final distance = device['distance'] ?? '--';
          final carAtGate = device['carAtGate'] == true;
          final gate = device['gate']?.toString() ?? 'unknown';
          final freeSlots =
              device['freeSlots'] ?? (3 - occupiedCount);

          // Check if all three parking slots are occupied
          final isParkingFull = occupiedCount >= 3;

          return Padding(
            padding: const EdgeInsets.all(16),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                const Text(
                  'Parking Overview',
                  style: TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 16),

                // Parking Full Alert
                if (isParkingFull)
                  Card(
                    color: Colors.red.shade100,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.red,
                            size: 35,
                          ),

                          const SizedBox(width: 12),

                          const Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'PARKING FULL',
                                  style: TextStyle(
                                    color: Colors.red,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),

                                SizedBox(height: 4),

                                Text(
                                  'All parking slots are occupied. '
                                  'No spaces available.',
                                  style: TextStyle(
                                    color: Colors.red,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                if (isParkingFull)
                  const SizedBox(height: 12),

                // Parking Summary
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),

                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,

                      children: [
                        _summaryItem(
                          'Total Slots',
                          '3',
                          Colors.blue,
                        ),

                        _summaryItem(
                          'Occupied',
                          '$occupiedCount',
                          Colors.red,
                        ),

                        _summaryItem(
                          'Available',
                          '$freeSlots',
                          Colors.green,
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // Barrier Control
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),

                    child: Column(
                      children: [
                        const Text(
                          'Barrier Control',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 10),

                        Text(
                          'Barrier is ${gate.toUpperCase()}',

                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: gate == 'open'
                                ? Colors.green
                                : Colors.red,
                          ),
                        ),

                        const SizedBox(height: 8),

                        Text(
                          carAtGate
                              ? 'Car detected at gate'
                              : 'No car at gate',
                        ),

                        Text(
                          'Ultrasonic Distance: $distance cm',
                        ),

                        const SizedBox(height: 12),

                        // OPEN and CLOSE
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () {
                                  sendGateCommand('open');
                                },
                                child: const Text('OPEN'),
                              ),
                            ),

                            const SizedBox(width: 12),

                            Expanded(
                              child: ElevatedButton(
                                onPressed: () {
                                  sendGateCommand('close');
                                },
                                child: const Text('CLOSE'),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 8),

                        // AUTOMATIC MODE
                        SizedBox(
                          width: double.infinity,

                          child: OutlinedButton(
                            onPressed: () {
                              sendGateCommand('auto');
                            },
                            child: const Text('AUTOMATIC MODE'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                const Text(
                  'Parking Slots',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 12),

                // Parking Slots
                Expanded(
                  child: GridView.builder(
                    itemCount: slotNames.length,

                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.2,
                    ),

                    itemBuilder: (context, index) {
                      final name = slotNames[index];
                      final slot = slots[name];

                      final occupied =
                          slot != null &&
                          slot['occupied'] == true;

                      final ledOn =
                          slot != null &&
                          slot['ledOn'] == true;

                      return Card(
                        color: occupied
                            ? Colors.red.shade50
                            : Colors.green.shade50,

                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,

                          children: [
                            Icon(
                              Icons.local_parking,
                              size: 42,

                              color: occupied
                                  ? Colors.red
                                  : Colors.green,
                            ),

                            const SizedBox(height: 8),

                            Text(
                              'Slot ${index + 1}',

                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const SizedBox(height: 6),

                            Text(
                              occupied
                                  ? 'Occupied'
                                  : 'Available',

                              style: TextStyle(
                                fontSize: 16,

                                color: occupied
                                    ? Colors.red
                                    : Colors.green,

                                fontWeight: FontWeight.bold,
                              ),
                            ),

                            const SizedBox(height: 5),

                            Text(
                              ledOn
                                  ? 'LED: ON'
                                  : 'LED: OFF',
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // Summary Item
  Widget _summaryItem(
    String title,
    String value,
    Color color,
  ) {
    return Column(
      children: [
        Text(
          value,

          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),

        Text(title),
      ],
    );
  }
}
