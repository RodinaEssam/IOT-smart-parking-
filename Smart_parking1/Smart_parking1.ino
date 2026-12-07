


#include <WiFi.h>
#include <Firebase_ESP_Client.h>
#include "addons/TokenHelper.h"
#include "addons/RTDBHelper.h"

// esp32_smart_parking_settings.ino
// Student: [Your name]            Module: Smart parking
//
// 3 IR sensors + 3 LEDs (parking slots), ultrasonic + servo (gate), Firebase RTDB
//   Car in a slot               -> that slot's LED turns OFF (empty -> LED ON)
//   Car at gate (ultrasonic)    -> servo lifts the gate up, closes after the car leaves
//   No free slot                -> gate does NOT open automatically
//   Thresholds (min/max distance, close delay) are read from Firebase /settings
//
// Library needed: "Firebase ESP Client" by Mobizt (Library Manager)


// =====================================================================
// EDIT THESE FOUR LINES
// =====================================================================
#define WIFI_SSID     "caribou"
#define WIFI_PASSWORD "caribou@2023"
#define API_KEY       "AIzaSyCD-uxvWT_Gr3PF4PqXr4l7RyOxJu7n3fw"
#define DATABASE_URL  "https://smart-parking-f30af-default-rtdb.firebaseio.com/"

// =====================================================================
// Pins (all on the same side of the ESP32)
// =====================================================================
#define TRIG_PIN   14
#define ECHO_PIN   13        // through the 1k / 2k voltage divider
#define SERVO_PIN  33

#define NUM_SLOTS  3
const int IR_PINS[NUM_SLOTS]  = {27, 34, 35};   // 34 and 35 are input-only: fine for sensors
const int LED_PINS[NUM_SLOTS] = {25, 26, 32};

// =====================================================================
// Adjustable settings (defaults; overwritten from Firebase /settings)
// =====================================================================
float minDistanceCm = 2.0;              // /settings/ultrasonicMinCm
float maxDistanceCm = 7.0;              // /settings/ultrasonicMaxCm
unsigned long gateCloseDelayMs = 2000;  // /settings/gateCloseDelayMs

#define SETTINGS_INTERVAL 5000          // read settings every 5 s

// =====================================================================
// Gate angles: 0 = arm down, 90 = arm horizontal, 180 = arm up
// =====================================================================
#define GATE_CLOSED_ANGLE  90
#define GATE_OPEN_ANGLE    175

// ---------- IR ----------
#define IR_DETECT_LEVEL LOW       // change to HIGH if your sensors are inverted

// ---------- PWM ----------
#define PWM_FREQ    50
#define PWM_BITS    16
#define PWM_CHANNEL 0             // core 2.x only

// ---------- Firebase ----------
FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;
bool firebaseReady = false;

// ---------- State ----------
bool gateOpen = false;
bool gateInitialized = false;
String gateMode = "auto";         // "auto", "open", "close" (from the app)
float distance = -1;
bool carAtGate = false;
bool slotOccupied[NUM_SLOTS] = {false, false, false};
unsigned long lastSeenMs = 0;

unsigned long lastSensorMs = 0;
unsigned long lastUploadMs = 0;
unsigned long lastCommandMs = 0;
unsigned long lastSettingsMs = 0;
unsigned long lastWifiTryMs = 0;
bool stateChanged = false;

// =====================================================================
// Servo
// =====================================================================
void servoWriteAngle(int angle) {
  angle = constrain(angle, 0, 180);
  int pulseUs = map(angle, 0, 180, 500, 2400);
  uint32_t duty = (uint32_t)((pulseUs / 20000.0) * 65535);   // 20 ms period
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcWrite(SERVO_PIN, duty);
#else
  ledcWrite(PWM_CHANNEL, duty);
#endif
}

void setGate(bool open) {
  if (gateInitialized && open == gateOpen) return;
  gateInitialized = true;
  gateOpen = open;
  servoWriteAngle(open ? GATE_OPEN_ANGLE : GATE_CLOSED_ANGLE);
  stateChanged = true;
  Serial.println(open ? ">>> GATE OPEN" : "<<< GATE CLOSED");
}

// =====================================================================
// Ultrasonic
// =====================================================================
float readDistanceCm() {
  digitalWrite(TRIG_PIN, LOW);
  delayMicroseconds(2);
  digitalWrite(TRIG_PIN, HIGH);
  delayMicroseconds(10);
  digitalWrite(TRIG_PIN, LOW);
  long duration = pulseIn(ECHO_PIN, HIGH, 30000);
  if (duration == 0) return -1;
  return duration * 0.0343 / 2.0;
}

// =====================================================================
// Firebase: upload status
// =====================================================================
void uploadStatus() {
  if (!firebaseReady || !Firebase.ready()) return;

  int freeSlots = 0;
  FirebaseJson json;
  json.set("distance", distance);
  json.set("carAtGate", carAtGate);
  json.set("gate", gateOpen ? "open" : "closed");

  for (int i = 0; i < NUM_SLOTS; i++) {
    String base = "slots/slot" + String(i + 1);
    json.set(base + "/occupied", slotOccupied[i]);
    json.set(base + "/ledOn", !slotOccupied[i]);
    if (!slotOccupied[i]) freeSlots++;
  }
  json.set("freeSlots", freeSlots);
  json.set("lastSeen/.sv", "timestamp");   // server time, lets the app show online/offline

  if (!Firebase.RTDB.updateNode(&fbdo, "/device", &json)) {
    Serial.println("Upload failed: " + fbdo.errorReason());
  }
}

// =====================================================================
// Firebase: read gate command from the app
// =====================================================================
void readCommand() {
  if (!firebaseReady || !Firebase.ready()) return;
  if (Firebase.RTDB.getString(&fbdo, "/control/gate")) {
    String m = fbdo.stringData();
    if ((m == "auto" || m == "open" || m == "close") && m != gateMode) {
      gateMode = m;
      stateChanged = true;
      Serial.println("Mode from app: " + gateMode);
    }
  }
}

// =====================================================================
// Firebase: read adjustable settings (one request for all three values)
// =====================================================================
void writeDefaultSettings() {
  FirebaseJson json;
  json.set("ultrasonicMinCm", minDistanceCm);
  json.set("ultrasonicMaxCm", maxDistanceCm);
  json.set("gateCloseDelayMs", (int)gateCloseDelayMs);
  if (Firebase.RTDB.setJSON(&fbdo, "/settings", &json)) {
    Serial.println("Settings node created with default values");
  } else {
    Serial.println("Could not create settings: " + fbdo.errorReason());
  }
}

void readSettings() {
  if (!firebaseReady || !Firebase.ready()) return;

  if (!Firebase.RTDB.getJSON(&fbdo, "/settings")) {
    Serial.println("Settings read failed (keeping current values): " + fbdo.errorReason());
    return;
  }

  // Node does not exist yet -> create it with the defaults
  if (fbdo.dataType() == "null") {
    writeDefaultSettings();
    return;
  }

  FirebaseJson &json = fbdo.jsonObject();
  FirebaseJsonData r;

  float newMin = minDistanceCm;
  float newMax = maxDistanceCm;
  long newDelay = (long)gateCloseDelayMs;

  if (json.get(r, "ultrasonicMinCm") && r.success) newMin = r.to<float>();
  if (json.get(r, "ultrasonicMaxCm") && r.success) newMax = r.to<float>();
  if (json.get(r, "gateCloseDelayMs") && r.success) newDelay = r.to<long>();

  bool changed = false;

  // Update the distance window only if valid
  if (newMin >= 0 && newMax > newMin && newMax <= 400) {
    if (newMin != minDistanceCm || newMax != maxDistanceCm) changed = true;
    minDistanceCm = newMin;
    maxDistanceCm = newMax;
  } else {
    Serial.println("Ignored invalid distance settings from Firebase");
  }

  // Update the close delay only if valid (0.5 s to 60 s)
  if (newDelay >= 500 && newDelay <= 60000) {
    if ((unsigned long)newDelay != gateCloseDelayMs) changed = true;
    gateCloseDelayMs = (unsigned long)newDelay;
  } else {
    Serial.println("Ignored invalid close delay from Firebase");
  }

  if (changed) {
    Serial.println("--- Firebase settings updated ---");
    Serial.print("Min distance: ");  Serial.print(minDistanceCm);  Serial.println(" cm");
    Serial.print("Max distance: ");  Serial.print(maxDistanceCm);  Serial.println(" cm");
    Serial.print("Close delay:  ");  Serial.print(gateCloseDelayMs); Serial.println(" ms");
  }
}

// =====================================================================
// WiFi + Firebase setup
// =====================================================================
void connectWiFi() {
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.print("Connecting to WiFi");
  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 15000) {
    delay(300);
    Serial.print(".");
  }
  Serial.println();
  if (WiFi.status() == WL_CONNECTED) {
    Serial.print("WiFi OK, IP: ");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("WiFi FAILED (gate and LEDs still work offline)");
  }
}

void setupFirebase() {
  if (WiFi.status() != WL_CONNECTED) return;

  config.api_key = API_KEY;
  config.database_url = DATABASE_URL;
  config.token_status_callback = tokenStatusCallback;

  if (Firebase.signUp(&config, &auth, "", "")) {   // anonymous sign-in
    firebaseReady = true;
    Serial.println("Firebase sign-in OK");
  } else {
    Serial.printf("Firebase sign-in failed: %s\n",
                  config.signer.signupError.message.c_str());
  }
  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);
}

// =====================================================================
// Setup
// =====================================================================
void setup() {
  Serial.begin(115200);
  delay(1000);
  Serial.println("\n=== Smart Parking Gate ===");

  pinMode(TRIG_PIN, OUTPUT);
  pinMode(ECHO_PIN, INPUT);

  for (int i = 0; i < NUM_SLOTS; i++) {
    pinMode(IR_PINS[i], INPUT);
    pinMode(LED_PINS[i], OUTPUT);
    digitalWrite(LED_PINS[i], HIGH);   // empty slot -> LED on
  }

#if ESP_ARDUINO_VERSION_MAJOR >= 3
  ledcAttach(SERVO_PIN, PWM_FREQ, PWM_BITS);
#else
  ledcSetup(PWM_CHANNEL, PWM_FREQ, PWM_BITS);
  ledcAttachPin(SERVO_PIN, PWM_CHANNEL);
#endif

  setGate(false);          // start closed
  connectWiFi();
  setupFirebase();
  readSettings();          // load thresholds right away
  stateChanged = true;     // send first status
}

// =====================================================================
// Loop
// =====================================================================
void loop() {
  unsigned long now = millis();

  // ---- Read adjustable settings every 5 seconds ----
  if (now - lastSettingsMs >= SETTINGS_INTERVAL) {
    lastSettingsMs = now;
    readSettings();
  }

  // ---- Sensors + logic every 100 ms ----
  if (now - lastSensorMs >= 100) {
    lastSensorMs = now;

    // Ultrasonic: car at the gate
    distance = readDistanceCm();
    bool near = (distance >= minDistanceCm && distance <= maxDistanceCm);
    if (near != carAtGate) stateChanged = true;
    carAtGate = near;

    // IR sensors + LEDs: car in slot -> LED off, empty -> LED on
    int freeSlots = 0;
    for (int i = 0; i < NUM_SLOTS; i++) {
      bool occupied = (digitalRead(IR_PINS[i]) == IR_DETECT_LEVEL);
      if (occupied != slotOccupied[i]) stateChanged = true;
      slotOccupied[i] = occupied;
      digitalWrite(LED_PINS[i], occupied ? LOW : HIGH);
      if (!occupied) freeSlots++;
    }

    // Gate
    if (gateMode == "open") {          // manual override from the app
      setGate(true);
    } else if (gateMode == "close") {
      setGate(false);
    } else {   // auto: opens only if a car is at the gate AND a slot is free
      if (carAtGate && freeSlots > 0) {
        lastSeenMs = now;
        setGate(true);
      } else if (gateOpen && now - lastSeenMs > gateCloseDelayMs) {
        setGate(false);
      }
    }

    Serial.print("Dist: ");
    if (distance < 0) Serial.print("--");
    else Serial.print(distance, 1);
    Serial.print(" cm | Gate: ");
    Serial.print(gateOpen ? "OPEN" : "CLOSED");
    Serial.print(" | Slots: ");
    for (int i = 0; i < NUM_SLOTS; i++) {
      Serial.print(slotOccupied[i] ? "[CAR]" : "[free]");
    }
    Serial.print(" | Free: ");
    Serial.print(freeSlots);
    Serial.print(" | Mode: ");
    Serial.println(gateMode);
  }

  // ---- Upload on change, or every 3 s (heartbeat) ----
  if (stateChanged || now - lastUploadMs >= 3000) {
    lastUploadMs = now;
    stateChanged = false;
    uploadStatus();
  }

  // ---- Read app command every 1 s ----
  if (now - lastCommandMs >= 1000) {
    lastCommandMs = now;
    readCommand();
  }

  // ---- Retry WiFi/Firebase if it was down at boot ----
  if (!firebaseReady && now - lastWifiTryMs >= 30000) {
    lastWifiTryMs = now;
    if (WiFi.status() != WL_CONNECTED) connectWiFi();
    setupFirebase();
  }
}