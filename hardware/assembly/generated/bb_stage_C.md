1. **C20** 100n — Board B: col 18j → col 16j. film, input coupling.
2. **R31** 1MΩ (brown-black-black-yellow-brown) — Board B: col 18i → col 22i. tip bleed: keeps the unplugged tip at 0 V so plugging in does not pop (review 2026-12-31).
3. **R3** 1MΩ (brown-black-black-yellow-brown) — Board B: col 16h → col 20h. input bias; Zin = R31 || R3 = 500k.
4. **R4** 1kΩ (brown-black-black-brown-brown) — Board B: col 16i → col 12i. gate series.
5. **R5** 4.7kΩ (yellow-violet-black-brown-brown) — Board B: col 10j → col 7j. feedback.
6. **R6** 22kΩ (red-red-black-red-brown) — Board B: col 7i → col 3i. gain set: G = 1 + 4.7k/22k = 1.21; omit for unity.
7. **C22** 10u/50V — Board B: col 10i → col 9i — **+ leg (the longer one) in col 10**, − leg (stripe side) in col 9. + at op-amp side.
8. **R7** 1kΩ (brown-black-black-brown-brown) — Board B: col 9h → col 5h. series into the Seed3.
9. **R8** 100kΩ (brown-black-black-orange-brown) — Board B: col 5j → col 1j. Seed pin DC reference (1.65 V).
10. **D5** 1N4148 — Board B: col 5g → col 2g — **band (cathode) toward col 5**. clamp to GND.
11. **D4** 1N4148 — Board B: col 8f → col 4f — **band (cathode) toward col 8**. clamp to 3V3A.
12. **R16** 100kΩ (brown-black-black-orange-brown) — Board B: col 1a → col 4a. VMID divider.
13. **R17** 100kΩ (brown-black-black-orange-brown) — Board B: col 4b → col 8b. VMID divider.
14. **C27** 1u — Board B: col 4c → col 6c. film, VMID filter.
15. Jumper (blue): Board B col 7h (bottom half) → Board B col 11j (bottom half).
16. Jumper (green): Board B col 3j (bottom half) → Board B col 11b (top half).
17. Jumper (green): Board B col 20j (bottom half) → Board B col 11c (top half).
18. Jumper (black): Board B col 2j (bottom half) → Board B bottom blue rail (GND).
19. Jumper (black): Board B col 22j (bottom half) → Board B bottom blue rail (GND).
20. Jumper (orange): Board B col 8j (bottom half) → Board B bottom red rail (+3V3A).
21. Jumper (yellow): Board B col 4j (bottom half) → Board B col 5i (bottom half).
22. Jumper (orange): Board B col 1b (top half) → Board B bottom red rail (+3V3A).
23. Jumper (black): Board B col 6a (top half) → Board B top blue rail (GND).
24. Jumper (violet): Board B col 4d (top half) → Board B col 1i (bottom half).
25. Wire (white): J1 1/4in TS IN **tip** → Board B col 18h (bottom half).
26. Wire (black): J1 1/4in TS IN **sleeve** → Board B bottom blue rail (GND).
