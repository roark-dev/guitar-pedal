1. **U4 7805** — Board A, columns 9–11, pins in rows c. U4 7805 + heatsink.
2. **C2** 100n — Board A: col 2a → col 3a. ceramic, across the DC jack.
3. **D1** 1N5817 — Board A: col 6b → col 2b — **band (cathode) toward col 6**. reverse-polarity series diode.
4. **C1** 100u/25V — Board A: col 6a → col 7a — **+ leg (the longer one) in col 6**, − leg (stripe side) in col 7. 9 V bulk.
5. **C3** 100n — Board A: col 9a → col 10a. ceramic at 7805 IN.
6. **D2** 1N4148 — Board A: col 8b → col 11b — **band (cathode) toward col 8**. 7805 reverse-current protection (OUT->IN).
7. **C4** 100u/25V — Board A: col 11a → col 12a — **+ leg (the longer one) in col 11**, − leg (stripe side) in col 12. 5 V bulk.
8. **C5** 100n — Board A: col 11d → col 12d. ceramic at 7805 OUT.
9. **FB2** 76R@100MHz — Board A: col 11e → col 14e. bead to ESP32 branch.
10. **D3** 1N5817 — Board A: col 18a → col 14a — **band (cathode) toward col 18**. blocks USB back-feed into the 5 V rail.
11. **C6** 100u/25V — Board A: col 18b → col 19b — **+ leg (the longer one) in col 18**, − leg (stripe side) in col 19. ESP32 TX-burst reservoir.
12. **C7** 100n — Board A: col 18c → col 19c. ceramic at ESP32 5V pin.
13. **FB1** 76R@100MHz — Board A: col 21a → col 24a. bead to Seed3 VIN.
14. **C8** 47u/25V — Board A: col 24b → col 25b — **+ leg (the longer one) in col 24**, − leg (stripe side) in col 25. Seed3 VIN bulk.
15. **C9** 100n — Board A: col 24c → col 25c. ceramic at Seed3 VIN.
16. Jumper (black): Board A col 3b (top half) → Board A top blue rail (GND).
17. Jumper (red): Board A col 6c (top half) → Board A top red rail (+9V).
18. Jumper (black): Board A col 7b (top half) → Board A top blue rail (GND).
19. Jumper (red): Board A top red rail (+9V) → Board A col 9b (top half).
20. Jumper (red): Board A col 8a (top half) → Board A col 9d (top half).
21. Jumper (black): Board A col 10b (top half) → Board A top blue rail (GND).
22. Jumper (black): Board A col 12b (top half) → Board A top blue rail (GND).
23. Jumper (black): Board A col 19a (top half) → Board A top blue rail (GND).
24. Jumper (red): Board A top red rail (+9V) → Board A col 21b (top half).
25. Jumper (black): Board A col 25a (top half) → Board A top blue rail (GND).
26. Jumper (black): Board A top blue rail (GND) → Board A bottom blue rail (GND).
27. Jumper (red): Board A top red rail (+9V) → Board B top red rail (+9V).
28. Jumper (black): Board A top blue rail (GND) → Board B top blue rail (GND).
29. Jumper (black): Board B top blue rail (GND) → Board B bottom blue rail (GND).
30. Jumper (black): Board A bottom blue rail (GND) → Board C top blue rail (GND).
31. Jumper (black): Board C top blue rail (GND) → Board C bottom blue rail (GND).
32. Wire (red): J4 DC-099 2.1mm **sleeve** → Board A col 2c (top half).
33. Wire (black): J4 DC-099 2.1mm **centre pin** → Board A col 3c (top half).
