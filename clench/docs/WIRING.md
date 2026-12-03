# Wiring (per band)

```
 Electrodes (3x snap leads on the forearm)
   SIG+ ──► BioAmp IN+        REF ──► BioAmp REF/GND
   SIG- ──► BioAmp IN-
                │
        BioAmp board                          XIAO ESP32S3
        VCC  ◄───────────────────────────────  3V3
        GND  ◄───────────────────────────────  GND
        OUT  ────────────────────────────────► A0 (GPIO1)

 LiPo 3.7 V ──► slide switch ──► XIAO BAT pads (via JST cable; check polarity!)

 Optional buzz motor:
   XIAO D2 ──[1 kΩ]──► NPN base;  emitter ► GND;  collector ► motor − ;  motor + ► 3V3
   1N4148 diode across the motor (stripe toward 3V3)
```

Rules
- Battery power only while electrodes touch skin. Flash firmware with electrodes **off** your arm.
- Confirm the BioAmp's supply range before connecting 3V3.
- Keep the sensor-to-A0 wire short (under 10 cm) and away from the motor wires.
- Check the LiPo cable polarity with a multimeter before the first plug-in.
