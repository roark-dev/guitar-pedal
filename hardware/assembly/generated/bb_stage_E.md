1. **C23** 10u/50V — Board B: col 27j → col 26j — **+ leg (the longer one) in col 27**, − leg (stripe side) in col 26. + at op-amp side.
2. **R9** 10kΩ (brown-black-black-red-brown) — Board B: col 27i → col 31i. inverting input R.
3. **R10** 10kΩ (brown-black-black-red-brown) — Board B: col 31j → col 35j. feedback, gain -1.
4. **R11** 100 Ω (brown-black-black-black-brown) — Board B: col 35i → col 39i. output series (1k fallback).
5. **C25** 10u/50V — Board B: col 39j → col 40j — **+ leg (the longer one) in col 39**, − leg (stripe side) in col 40. + at op-amp side.
6. **R12** 10kΩ (brown-black-black-red-brown) — Board B: col 40i → col 44i. jack pull-down; 10k (was 100k) so the bias power-up ramp is differentiated away (review 2026-12-31).
7. **C32** 10u/50V — Board B: col 42a → col 41a — **+ leg (the longer one) in col 42**, − leg (stripe side) in col 41. + at op-amp side (stereo option).
8. **R27** 10kΩ (brown-black-black-red-brown) — Board B: col 42b → col 46b. .
9. **R28** 10kΩ (brown-black-black-red-brown) — Board B: col 46a → col 50a. .
10. **R29** 100 Ω (brown-black-black-black-brown) — Board B: col 50b → col 54b. output series (1k fallback).
11. **C34** 10u/50V — Board B: col 54a → col 55a — **+ leg (the longer one) in col 54**, − leg (stripe side) in col 55. + at op-amp side.
12. **R30** 10kΩ (brown-black-black-red-brown) — Board B: col 55b → col 59b. jack pull-down; 10k (was 100k), see R12.
13. Jumper (blue): Board B col 30j (bottom half) → Board B col 35h (bottom half).
14. Jumper (black): Board B col 44j (bottom half) → Board B bottom blue rail (GND).
15. Jumper (blue): Board B col 31a (top half) → Board B col 50c (top half).
16. Jumper (violet): Board B col 32a (top half) → Board B col 46c (top half).
17. Jumper (black): Board B col 59a (top half) → Board B top blue rail (GND).
18. Wire (white): J2 1/4in TS OUT L **tip** → Board B col 40h (bottom half).
19. Wire (black): J2 1/4in TS OUT L **sleeve** → Board B bottom blue rail (GND).
20. Wire (grey): J3 1/4in TS OUT R **tip** → Board B col 55c (top half).
21. Wire (black): J3 1/4in TS OUT R **sleeve** → Board B top blue rail (GND).
