
/*
  ESP32 Feeder Firmware + Harmonogram (DS3231 + JSON + RTC sync + Level)
*/

#include <time.h>  // для NTP через configTime
#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>
#include <ESPmDNS.h>
#include <Wire.h>
#include <RTClib.h>
#include <ArduinoJson.h>

// ====== NOWE: VL53L0X ======
#include <Adafruit_VL53L0X.h>

// ====== Piny hardware'u ======
// HC-SR04 USUNIĘTY
// const int TRIG_PIN = 5;
// const int ECHO_PIN = 18;

const int SDA_PIN = 21;   // DS3231 I2C SDA (główna szyna I2C)
const int SCL_PIN = 22;   // DS3231 I2C SCL

// OSOBNA SZYNA I2C DLA VL53L0X
const int TOF_SDA_PIN = 16; // VL53L0X SDA
const int TOF_SCL_PIN = 4;  // VL53L0X SCL

const int STEP_PIN = 32;  // DRV8825 STEP
const int DIR_PIN  = 33;  // DRV8825 DIR
const int LED_PIN  = 27;  // LED statusu
const int EN_PIN   = 14;  // DRV8825 EN (aktywny niski)

const char* NTP_SERVER = "pool.ntp.org";
// Польша: UTC+1, летом +2. Для простоты można zadать фиксированный сдвиг:
const long  GMT_OFFSET_SEC = 3600;      // +1h
const int   DAYLIGHT_OFFSET_SEC = 3600; // ещё +1h летом (можно 0, jeśli nie ważne)

// ====== RTC DS3231 ======
RTC_DS3231 rtc;

// ====== NOWE: obiekt VL53L0X + druga szyna I2C ======
TwoWire WireToF = TwoWire(1);      // drugi kontroler I2C w ESP32
Adafruit_VL53L0X tof = Adafruit_VL53L0X();

// ====== Harmonogram ======
struct FeedEvent {
  int weekday; // 0=PN ... 6=ND
  int hour;    // 0..23
  int minute;  // 0..59
  int grams;   // >0
};

const int MAX_FEED_EVENTS = 64;
FeedEvent scheduleEvents[MAX_FEED_EVENTS];
int scheduleEventCount = 0;
bool scheduleEnabled = false;

// ostatnia sprawdzona minuta
int lastCheckYear   = -1;
int lastCheckMonth  = -1;
int lastCheckDay    = -1;
int lastCheckHour   = -1;
int lastCheckMinute = -1;

// ====== Ręczny tryb pracy silnika ======
volatile int motorDir = 0;                   // -1 = CCW, 0 = stop, 1 = CW
const unsigned long STEP_INTERVAL_US = 1000; // prędkość
unsigned long lastStepMicros = 0;

// ====== Dozowanie karmy po czasie ======
const float GRAMS_PER_SECOND = 5.0f;         // DO KALIBRACJI

const unsigned long MAX_FEED_MS  = 15000;    // maks. 15 s non stop
const unsigned long COOL_DOWN_MS = 30000;    // 30 s przerwy

// ====== Parametry zbiornika (do poziomu) ======
const float BIN_HEIGHT_CM = 20.0f;           // wysokość cylindra ok. 20 cm

// ====== Wi-Fi / HTTP ======
Preferences prefs;
WebServer server(80);

const char* AP_SSID = "FeederSetup";
const char* AP_PASS = "12345678";

struct WifiConfig {
  String ssid;
  String pass;
};

// ====== NVS: konfiguracja Wi-Fi ======
WifiConfig loadConfig() {
  WifiConfig cfg;
  prefs.begin("wifi", true);
  cfg.ssid = prefs.getString("ssid", "");
  cfg.pass = prefs.getString("pass", "");
  prefs.end();
  return cfg;
}

void saveConfig(const String& ssid, const String& pass) {
  prefs.begin("wifi", false);
  prefs.putString("ssid", ssid);
  prefs.putString("pass", pass);
  prefs.end();
}

// ====== NVS: harmonogram ======
String loadScheduleJsonFromNvs() {
  prefs.begin("schedule", true);
  String json = prefs.getString("json", "");
  prefs.end();
  return json;
}

void saveScheduleJsonToNvs(const String& json) {
  prefs.begin("schedule", false);
  prefs.putString("json", json);
  prefs.end();
}

void clearScheduleInNvs() {
  prefs.begin("schedule", false);
  prefs.remove("json");
  prefs.end();
}

// ====== Sterownik DRV8825 ======
void enableDriver() {
  digitalWrite(EN_PIN, LOW);
}

void disableDriver() {
  digitalWrite(EN_PIN, HIGH);
}

// ====== Tryb AP (konfiguracja Wi-Fi) ======
void handlePortalPage() {
  String html = R"(
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="utf-8" />
      <title>Konfiguracja Wi-Fi karmnika</title>
    </head>
    <body>
      <h2>Konfiguracja Wi-Fi dla karmnika</h2>
      <form method="POST" action="/setup">
        <label>SSID domowej sieci Wi-Fi:</label><br>
        <input name="ssid"><br><br>

        <label>Hasło:</label><br>
        <input name="pass" type="password"><br><br>

        <button type="submit">Zapisz i zrestartuj</button>
      </form>
      <p>Po zapisaniu ustawień urządzenie zostanie zrestartowane
      i spróbuje połączyć z domową siecią Wi-Fi.</p>
    </body>
    </html>
  )";

  server.send(200, "text/html", html);
}

void handleSetupPost() {
  if (!server.hasArg("ssid") || !server.hasArg("pass")) {
    server.send(400, "text/plain", "Brak wymaganych parametrów: ssid/pass");
    return;
  }

  String ssid = server.arg("ssid");
  String pass = server.arg("pass");

  saveConfig(ssid, pass);
  server.send(200, "text/plain", "Konfiguracja Wi-Fi zapisana. Urządzenie zostanie zrestartowane.");

  delay(500);
  ESP.restart();
}

void startApSetupMode() {
  Serial.println("=== TRYB AP: KONFIGURACJA WI-FI ===");
  WiFi.mode(WIFI_AP);
  WiFi.softAP(AP_SSID, AP_PASS);
  IPAddress ip = WiFi.softAPIP();
  Serial.print("AP SSID: "); Serial.println(AP_SSID);
  Serial.print("AP IP:   "); Serial.println(ip);

  disableDriver();
  digitalWrite(LED_PIN, LOW);

  server.stop();
  server.on("/", HTTP_GET, handlePortalPage);
  server.on("/setup", HTTP_POST, handleSetupPost);
  server.begin();

  Serial.println("Serwer HTTP do konfiguracji wystartował");
}

// ====== Parsowanie JSON harmonogramu ======
bool parseScheduleJson(const String& json) {
  DynamicJsonDocument doc(4096);

  DeserializationError err = deserializeJson(doc, json);
  if (err) {
    Serial.print("Błąd parsowania JSON harmonogramu: ");
    Serial.println(err.c_str());
    return false;
  }

  scheduleEventCount = 0;
  scheduleEnabled = doc["enabled"] | false;

  JsonArray entries = doc["entries"].as<JsonArray>();
  if (entries.isNull()) {
    Serial.println("Brak pola 'entries' – harmonogram pusty.");
    return true;
  }

  for (JsonObject e : entries) {
    if (scheduleEventCount >= MAX_FEED_EVENTS) {
      Serial.println("Osiągnięto MAX_FEED_EVENTS, reszta wpisów pominięta.");
      break;
    }

    int weekday = e["weekday"] | -1;
    int hour    = e["hour"]    | -1;
    int minute  = e["minute"]  | -1;
    int grams   = e["grams"]   | -1;

    if (weekday < 0 || weekday > 6 ||
        hour    < 0 || hour    > 23 ||
        minute  < 0 || minute  > 59 ||
        grams   <= 0) {
      Serial.println("Pominięto nieprawidłowy wpis harmonogramu.");
      continue;
    }

    FeedEvent ev;
    ev.weekday = weekday;
    ev.hour    = hour;
    ev.minute  = minute;
    ev.grams   = grams;

    scheduleEvents[scheduleEventCount++] = ev;
  }

  Serial.print("parseScheduleJson: wczytano zdarzeń: ");
  Serial.println(scheduleEventCount);
  return true;
}

void loadScheduleFromNvs() {
  String json = loadScheduleJsonFromNvs();
  if (json.length() == 0) {
    Serial.println("Brak zapisanego harmonogramu w NVS.");
    scheduleEventCount = 0;
    scheduleEnabled = false;
    return;
  }

  Serial.println("Znaleziono JSON harmonogramu w NVS:");
  Serial.println(json);

  if (!parseScheduleJson(json)) {
    Serial.println("Błąd parsowania harmonogramu z NVS – czyszczę lokalnie.");
    scheduleEventCount = 0;
    scheduleEnabled = false;
  }
}

// ====== Status / ręczne sterowanie ======
void handleRootStatus() {
  String dirStr = "stop";
  if (motorDir > 0) dirStr = "cw";
  else if (motorDir < 0) dirStr = "ccw";

  String json = "{";
  json += "\"motor_running\":"; json += (motorDir != 0 ? "true" : "false"); json += ",";
  json += "\"motor_dir\":\"" + dirStr + "\",";
  json += "\"schedule_enabled\":"; json += (scheduleEnabled ? "true" : "false");
  json += "}";

  server.send(200, "application/json", json);
}

void handleMotorStart() {
  Serial.println("HTTP /motor/start");

  if (!server.hasArg("dir")) {
    server.send(400, "text/plain", "Brak parametru 'dir' (cw/ccw)");
    return;
  }

  String dir = server.arg("dir");
  if (dir == "cw") {
    motorDir = 1;
    digitalWrite(DIR_PIN, HIGH);
  } else if (dir == "ccw") {
    motorDir = -1;
    digitalWrite(DIR_PIN, LOW);
  } else {
    server.send(400, "text/plain", "Nieprawidłowa wartość 'dir', użyj cw lub ccw");
    return;
  }

  enableDriver();
  digitalWrite(LED_PIN, HIGH);

  server.send(200, "text/plain", "Silnik uruchomiony");
}

void handleMotorStop() {
  Serial.println("HTTP /motor/stop");

  motorDir = 0;
  digitalWrite(LED_PIN, LOW);
  disableDriver();

  server.send(200, "text/plain", "Silnik zatrzymany");
}

// ====== Dozowanie po czasie ======
void feedForDurationMs(unsigned long durationMs) {
  enableDriver();
  digitalWrite(LED_PIN, HIGH);

  unsigned long startMs = millis();

  while (millis() - startMs < durationMs) {
    // 18 kroków w przód
    digitalWrite(DIR_PIN, HIGH);
    for (int i = 0; i < 18; i++) {
      digitalWrite(STEP_PIN, HIGH);
      delayMicroseconds(3);
      digitalWrite(STEP_PIN, LOW);
      delayMicroseconds(STEP_INTERVAL_US);
    }

    // 10 kroków w tył
    digitalWrite(DIR_PIN, LOW);
    for (int i = 0; i < 10; i++) {
      digitalWrite(STEP_PIN, HIGH);
      delayMicroseconds(3);
      digitalWrite(STEP_PIN, LOW);
      delayMicroseconds(STEP_INTERVAL_US);
    }
  }

  disableDriver();
  digitalWrite(LED_PIN, LOW);
}

void dispenseGrams(float grams) {
  if (grams <= 0.0f) {
    Serial.println("dispenseGrams: grams <= 0, nic nie robimy");
    return;
  }

  float seconds = grams / GRAMS_PER_SECOND;
  unsigned long totalMs = (unsigned long)(seconds * 1000.0f);

  Serial.print("Żądana porcja: ");
  Serial.print(grams);
  Serial.print(" g, szacowany czas: ");
  Serial.print(totalMs);
  Serial.println(" ms");

  while (totalMs > 0) {
    unsigned long chunk = (totalMs > MAX_FEED_MS) ? MAX_FEED_MS : totalMs;

    Serial.print("Porcja pracy silnika: ");
    Serial.print(chunk);
    Serial.println(" ms");

    feedForDurationMs(chunk);

    if (totalMs > MAX_FEED_MS) {
      Serial.println("Przerwa na ostudzenie drivera...");
      delay(COOL_DOWN_MS);
    }

    if (totalMs > chunk) {
      totalMs -= chunk;
    } else {
      totalMs = 0;
    }
  }

  Serial.println("dispenseGrams: zakończono dozowanie");
}

void handleFeedByGrams() {
  Serial.println("HTTP /feed");

  if (!server.hasArg("grams")) {
    server.send(400, "text/plain", "Brak parametru 'grams'");
    return;
  }

  float grams = server.arg("grams").toFloat();
  if (grams <= 0.0f) {
    server.send(400, "text/plain", "Nieprawidłowa wartość 'grams'");
    return;
  }

  if (grams > 500.0f) {
    server.send(400, "text/plain", "Żądana porcja jest zbyt duża");
    return;
  }

  server.send(200, "text/plain", "Porcja karmy jest wydawana...");

  dispenseGrams(grams);
}

// ====== Endpoints harmonogramu ======
void handleGetSchedule() {
  String json = loadScheduleJsonFromNvs();
  if (json.length() == 0) {
    json = "{\"enabled\":false,\"entries\":[]}";
  }
  server.send(200, "application/json", json);
}

void handleSetSchedule() {
  Serial.println("HTTP /schedule/set");

  String body = server.arg("plain");
  if (body.length() == 0) {
    server.send(400, "text/plain", "Brak ciała JSON (Content-Type: application/json)");
    return;
  }

  if (!parseScheduleJson(body)) {
    server.send(400, "text/plain", "Błąd parsowania JSON harmonogramu");
    return;
  }

  saveScheduleJsonToNvs(body);
  server.send(200, "text/plain", "Harmonogram zapisany");
}

void handleClearSchedule() {
  Serial.println("HTTP /schedule/clear");
  clearScheduleInNvs();
  scheduleEventCount = 0;
  scheduleEnabled = false;
  server.send(200, "text/plain", "Harmonogram wyczyszczony");
}

// ====== Endpoints czasu RTC ======
void handleTimeGet() {
  if (!rtc.begin()) {
    server.send(500, "text/plain", "RTC error");
    return;
  }
  DateTime now = rtc.now();
  int rtcDow = now.dayOfTheWeek();
  int appDow = (rtcDow + 6) % 7;

  String json = "{";
  json += "\"year\":" + String(now.year()) + ",";
  json += "\"month\":" + String(now.month()) + ",";
  json += "\"day\":" + String(now.day()) + ",";
  json += "\"hour\":" + String(now.hour()) + ",";
  json += "\"minute\":" + String(now.minute()) + ",";
  json += "\"second\":" + String(now.second()) + ",";
  json += "\"rtc_weekday\":" + String(rtcDow) + ",";
  json += "\"app_weekday\":" + String(appDow);
  json += "}";

  server.send(200, "application/json", json);
}

void handleTimeSet() {
  Serial.println("HTTP /time/set");

  String body = server.arg("plain");
  if (body.length() == 0) {
    server.send(400, "text/plain", "Brak ciała JSON");
    return;
  }

  DynamicJsonDocument doc(512);
  DeserializationError err = deserializeJson(doc, body);
  if (err) {
    server.send(400, "text/plain", "Błąd parsowania JSON");
    return;
  }

  int year   = doc["year"]   | -1;
  int month  = doc["month"]  | -1;
  int day    = doc["day"]    | -1;
  int hour   = doc["hour"]   | 0;
  int minute = doc["minute"] | 0;
  int second = doc["second"] | 0;

  if (year < 2020 || month < 1 || month > 12 ||
      day < 1 || day > 31 ||
      hour < 0 || hour > 23 ||
      minute < 0 || minute > 59 ||
      second < 0 || second > 59) {
    server.send(400, "text/plain", "Nieprawidłowe pola daty/czasu");
    return;
  }

  if (!rtc.begin()) {
    server.send(500, "text/plain", "RTC error");
    return;
  }

  rtc.adjust(DateTime(year, month, day, hour, minute, second));
  Serial.print("RTC ustawiony na: ");
  Serial.print(year); Serial.print("-");
  Serial.print(month); Serial.print("-");
  Serial.print(day); Serial.print(" ");
  Serial.print(hour); Serial.print(":");
  Serial.print(minute); Serial.print(":");
  Serial.println(second);

  server.send(200, "text/plain", "RTC updated");
}

// ====== Pomiar poziomu karmy (VL53L0X zamiast HC-SR04) ======

// Prosty pojedynczy pomiar. Jeśli chcesz — można łatwo zrobić medianę z kilku odczytów.
float measureDistanceCm() {
  VL53L0X_RangingMeasurementData_t measure;
  tof.rangingTest(&measure, false); // false = bez debug

  if (measure.RangeStatus != 4) {   // 4 = błąd
    float cm = measure.RangeMilliMeter / 10.0f;
    return cm;
  } else {
    return -1.0f; // brak wiarygodnego odczytu
  }
}

float computeFillPercent(float distanceCm) {
  if (distanceCm < 0.0f) return -1.0f;         // brak danych
  if (distanceCm >= BIN_HEIGHT_CM) return 0.0f;
  if (distanceCm <= 0.0f) return 100.0f;

  float pct = (1.0f - (distanceCm / BIN_HEIGHT_CM)) * 100.0f;
  if (pct < 0.0f) pct = 0.0f;
  if (pct > 100.0f) pct = 100.0f;
  return pct;
}

void handleLevel() {
  float dist = measureDistanceCm();
  float fill = computeFillPercent(dist);

  // ===== Тестовое поведение LED =====
  // Jeśli pomiar jest poprawny i dystans < 20 cm – włącz LED,
  // w przeciwnym razie wyłącz.
  if (dist > 0 && dist < 20.0f) {
    digitalWrite(LED_PIN, HIGH);
  } else {
    digitalWrite(LED_PIN, LOW);
  }

  // Logi w Serial, żeby widzieć, co się dzieje
  Serial.print("LEVEL: dist=");
  Serial.print(dist, 1);
  Serial.print(" cm, fill=");
  Serial.print(fill, 1);
  Serial.println(" %");

  String json = "{";
  json += "\"distance_cm\":" + String(dist, 1) + ",";
  json += "\"fill_percent\":" + String(fill, 1);
  json += "}";

  server.send(200, "application/json", json);
}


// ====== Tryb STA ======
void startStaMode(const WifiConfig& cfg) {
  Serial.println("=== TRYB STA (GŁÓWNY) ===");
  Serial.print("Łączenie z SSID: ");
  Serial.println(cfg.ssid);

  WiFi.mode(WIFI_STA);
  WiFi.begin(cfg.ssid.c_str(), cfg.pass.c_str());

  unsigned long start = millis();
  const unsigned long timeout = 15000;

  while (WiFi.status() != WL_CONNECTED && millis() - start < timeout) {
    delay(500);
    Serial.print(".");
  }
  Serial.println();

  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("Nie udało się połączyć z Wi-Fi, przejście do trybu AP");
    startApSetupMode();
    return;
  }

  Serial.print("Połączono z Wi-Fi, adres IP: ");
  Serial.println(WiFi.localIP());

  // --- nowy blok: NTP -> RTC ---
  configTime(GMT_OFFSET_SEC, DAYLIGHT_OFFSET_SEC, NTP_SERVER);

  Serial.println("Oczekiwanie na czas z NTP...");
  struct tm timeinfo;
  if (getLocalTime(&timeinfo, 10000)) { // timeout 10 s
    Serial.println("Odebrano czas z NTP.");
    // ustawiamy RTC na ten czas
    if (rtc.begin()) {
      rtc.adjust(DateTime(
        timeinfo.tm_year + 1900,
        timeinfo.tm_mon + 1,
        timeinfo.tm_mday,
        timeinfo.tm_hour,
        timeinfo.tm_min,
        timeinfo.tm_sec
      ));
      Serial.println("RTC zsynchronizowany z NTP.");
    } else {
      Serial.println("Nie udało się nawiązać RTC przy synchronizacji NTP.");
    }
  } else {
    Serial.println("Nie udało się pobrać czasu z NTP (brak internetu?). "
                   "Pozostawiam RTC bez zmian.");
  }

  if (!MDNS.begin("feeder")) {
    Serial.println("Błąd uruchamiania mDNS");
  } else {
    Serial.println("mDNS uruchomiony: http://feeder.local");
    MDNS.addService("http", "tcp", 80);
  }

  disableDriver();
  digitalWrite(LED_PIN, LOW);

  loadScheduleFromNvs();

  server.stop();
  server.on("/", HTTP_GET, handleRootStatus);
  server.on("/status", HTTP_ANY, handleRootStatus);
  server.on("/motor/start", HTTP_ANY, handleMotorStart);
  server.on("/motor/stop",  HTTP_ANY, handleMotorStop);
  server.on("/feed",        HTTP_ANY, handleFeedByGrams);

  // harmonogram
  server.on("/schedule",       HTTP_GET,  handleGetSchedule);
  server.on("/schedule/set",   HTTP_POST, handleSetSchedule);
  server.on("/schedule/clear", HTTP_ANY,  handleClearSchedule);

  // czas RTC
  server.on("/time",     HTTP_GET,  handleTimeGet);
  server.on("/time/set", HTTP_POST, handleTimeSet);

  // poziom karmy
  server.on("/level",    HTTP_GET,  handleLevel);

  server.begin();

  Serial.println("Serwer HTTP API wystartował");
}

// ====== Niebokująca obsługa kroków ======
void stepperLoop() {
  if (motorDir == 0) return;

  unsigned long now = micros();
  if (now - lastStepMicros >= STEP_INTERVAL_US) {
    lastStepMicros = now;

    digitalWrite(STEP_PIN, HIGH);
    delayMicroseconds(3);
    digitalWrite(STEP_PIN, LOW);
  }
}

// ====== Mapowanie dni tygodnia RTClib -> 0=PN..6=ND ======
int mapRtcWeekdayToApp(int rtcDow) {
  return (rtcDow + 6) % 7; // 0=Sunday..6=Saturday -> 0=PN..6=ND
}

// ====== Sprawdzanie harmonogramu ======
void checkAndRunSchedule() {
  if (!scheduleEnabled || scheduleEventCount == 0) return;
  if (!rtc.begin()) return;

  DateTime now = rtc.now();

  if (now.year()  == lastCheckYear &&
      now.month() == lastCheckMonth &&
      now.day()   == lastCheckDay &&
      now.hour()  == lastCheckHour &&
      now.minute()== lastCheckMinute) {
    return;
  }

  lastCheckYear   = now.year();
  lastCheckMonth  = now.month();
  lastCheckDay    = now.day();
  lastCheckHour   = now.hour();
  lastCheckMinute = now.minute();

  int rtcDow = now.dayOfTheWeek();
  int appDow = mapRtcWeekdayToApp(rtcDow);
  int hour   = now.hour();
  int minute = now.minute();

  Serial.print("checkAndRunSchedule: dow=");
  Serial.print(appDow);
  Serial.print(" time=");
  Serial.print(hour);
  Serial.print(":");
  Serial.println(minute);

  for (int i = 0; i < scheduleEventCount; i++) {
    FeedEvent &ev = scheduleEvents[i];
    if (ev.weekday == appDow &&
        ev.hour    == hour &&
        ev.minute  == minute) {
      Serial.print("Harmonogram: wyzwalanie karmienia ");
      Serial.print(ev.grams);
      Serial.println(" g");
      dispenseGrams(ev.grams);
    }
  }
}

// ====== SETUP / LOOP ======
void setup() {
  Serial.begin(115200);
  delay(200);

  pinMode(STEP_PIN, OUTPUT);
  pinMode(DIR_PIN, OUTPUT);
  pinMode(LED_PIN, OUTPUT);
  pinMode(EN_PIN, OUTPUT);

  digitalWrite(STEP_PIN, LOW);
  digitalWrite(DIR_PIN, LOW);
  digitalWrite(LED_PIN, LOW);
  disableDriver();

  // HC-SR04 już nie używamy:
  // pinMode(TRIG_PIN, OUTPUT);
  // pinMode(ECHO_PIN, INPUT);

  // Główna szyna I2C (RTC DS3231)
  Wire.begin(SDA_PIN, SCL_PIN);
  if (!rtc.begin()) {
    Serial.println("Błąd inicjalizacji DS3231 (RTC).");
  } else {
    if (rtc.lostPower()) {
      Serial.println("RTC zgubił zasilanie – przy najbliższym połączeniu z Wi-Fi "
                   "czas zostanie ustawiony z NTP.");
    }
  }

  // Druga szyna I2C dla VL53L0X
  Serial.println("Inicjalizacja VL53L0X na osobnej szynie I2C...");
  WireToF.begin(TOF_SDA_PIN, TOF_SCL_PIN);

  // Adres VL53L0X = 0x29 (standardowy)
  if (!tof.begin(0x29, false, &WireToF)) {
    Serial.println("Błąd! Czujnik VL53L0X nie został wykryty.");
    Serial.println("Sprawdź połączenia SDA=16, SCL=4, VIN=5V, GND.");
    // while(1);  // jeśli chcesz zatrzymać program przy braku czujnika
  } else {
    Serial.println("VL53L0X OK.");
  }


  WifiConfig cfg = loadConfig();
  if (cfg.ssid.isEmpty()) {
    Serial.println("Brak konfiguracji Wi-Fi – start w trybie AP.");
    startApSetupMode();
  } else {
    Serial.println("Znaleziono konfigurację Wi-Fi – próba połączenia.");
    startStaMode(cfg);
  }
}

void loop() {
  server.handleClient();
  stepperLoop();
  checkAndRunSchedule();
}
