1. **U1 TLC2272** — Board B, columns 10–13, pins in rows e and f. U1 TLC2272 (notch LEFT).
2. **U2 TL072** — Board B, columns 30–33, pins in rows e and f. U2 TL072 (notch LEFT).
3. **C12** 47u/25V — Board B: across the top rails, + leg in the red (+9V) rail, − leg in the blue (GND) rail, near column 26. analog +9 V rail bulk, near the TL072s.
4. **C13** 100n — Board B: col 10a → col 8a. film, across U1 pins 8-4.
5. **R1** 10kΩ (brown-black-black-red-brown) — Board B: col 21a → col 17a. VBIAS_IN divider top (with R26).
6. **R26** 4.7kΩ (yellow-violet-black-brown-brown) — Board B: col 17b → col 13b. in series with R1.
7. **R2** 22kΩ (red-red-black-red-brown) — Board B: col 13c → col 9c. VBIAS_IN divider bottom -> 5.15 V.
8. **C15** 100u/25V — Board B: col 13a → col 14a — **+ leg (the longer one) in col 13**, − leg (stripe side) in col 14. VBIAS_IN filter.
9. **C14** 100n — Board B: col 30a → col 28a. film, across U2 pins 8-4.
10. **R14** 22kΩ (red-red-black-red-brown) — Board B: col 37a → col 33a. VBIAS_OUT divider top.
11. **R15** 22kΩ (red-red-black-red-brown) — Board B: col 33b → col 29b. VBIAS_OUT divider bottom -> 4.3 V.
12. **C26** 100u/25V — Board B: col 33c → col 34c — **+ leg (the longer one) in col 33**, − leg (stripe side) in col 34. VBIAS_OUT filter.
13. Jumper (red): Board B col 10b (top half) → Board B top red rail (+9V).
14. Jumper (black): Board B col 8b (top half) → Board B top blue rail (GND).
15. Jumper (black): Board B col 13j (bottom half) → Board B bottom blue rail (GND).
16. Jumper (blue): Board B col 11a (top half) → Board B col 12a (top half).
17. Jumper (red): Board B col 21b (top half) → Board B top red rail (+9V).
18. Jumper (black): Board B col 9a (top half) → Board B top blue rail (GND).
19. Jumper (black): Board B col 14b (top half) → Board B top blue rail (GND).
20. Jumper (red): Board B col 30b (top half) → Board B top red rail (+9V).
21. Jumper (black): Board B col 28b (top half) → Board B top blue rail (GND).
22. Jumper (black): Board B col 33j (bottom half) → Board B bottom blue rail (GND).
23. Jumper (green): Board B col 32j (bottom half) → Board B col 33d (top half).
24. Jumper (red): Board B col 37b (top half) → Board B top red rail (+9V).
25. Jumper (black): Board B col 29a (top half) → Board B top blue rail (GND).
26. Jumper (black): Board B col 34a (top half) → Board B top blue rail (GND).
