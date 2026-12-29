1. **C20** 100n — Board B: col 18j → col 16j. film, input coupling.
2. **R3** 1MΩ (brown-black-black-yellow-brown) — Board B: col 16i → col 20i. input impedance / bias.
3. **R4** 1kΩ (brown-black-black-brown-brown) — Board B: col 16h → col 12h. gate series.
4. **R5** 4.7kΩ (yellow-violet-black-brown-brown) — Board B: col 10j → col 7j. feedback.
5. **R6** 22kΩ (red-red-black-red-brown) — Board B: col 7i → col 3i. gain set: G = 1 + 4.7k/22k = 1.21; omit for unity.
6. **C22** 10u/50V — Board B: col 10i → col 9i — **+ leg (the longer one) in col 10**, − leg (stripe side) in col 9. + at op-amp side.
7. **R7** 1kΩ (brown-black-black-brown-brown) — Board B: col 9h → col 5h. series into the Seed3.
8. **R8** 100kΩ (brown-black-black-orange-brown) — Board B: col 5j → col 1j. Seed pin DC reference (1.65 V).
9. **D5** 1N4148 — Board B: col 5g → col 2g — **band (cathode) toward col 5**. clamp to GND.
10. **D4** 1N4148 — Board B: col 8f → col 4f — **band (cathode) toward col 8**. clamp to 3V3A.
11. **R16** 100kΩ (brown-black-black-orange-brown) — Board B: col 1a → col 4a. VMID divider.
12. **R17** 100kΩ (brown-black-black-orange-brown) — Board B: col 4b → col 8b. VMID divider.
13. **C27** 1u — Board B: col 4c → col 6c. film, VMID filter.
14. Jumper (blue): Board B col 7h (bottom half) → Board B col 11j (bottom half).
15. Jumper (green): Board B col 3j (bottom half) → Board B col 11b (top half).
16. Jumper (green): Board B col 20j (bottom half) → Board B col 11c (top half).
17. Jumper (black): Board B col 2j (bottom half) → Board B bottom blue rail (GND).
18. Jumper (orange): Board B col 8j (bottom half) → Board B bottom red rail (+3V3A).
19. Jumper (yellow): Board B col 4j (bottom half) → Board B col 5i (bottom half).
20. Jumper (orange): Board B col 1b (top half) → Board B bottom red rail (+3V3A).
21. Jumper (black): Board B col 6a (top half) → Board B top blue rail (GND).
22. Jumper (violet): Board B col 4d (top half) → Board B col 1i (bottom half).
23. Wire (white): J1 1/4in TS IN **tip** → Board B col 18i (bottom half).
24. Wire (black): J1 1/4in TS IN **sleeve** → Board B bottom blue rail (GND).
