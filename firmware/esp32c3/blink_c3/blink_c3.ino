// Chunk-0 prove-out: blink the Super Mini's on-board LED (GPIO8, active low).
const int LED = 8;
void setup() { pinMode(LED, OUTPUT); }
void loop() { digitalWrite(LED, LOW); delay(200); digitalWrite(LED, HIGH); delay(800); }
