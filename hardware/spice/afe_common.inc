* ---------------------------------------------------------------------------
* BT-pedal analog front end -- shared circuit definitions (ngspice)
* Included by 01_input_stage.cir, 02_output_stage.cir, 03_bias_psrr.cir,
* 04_passthrough.cir.  Reference designators match the KiCad schematic.
* Supply: single +9 V pedal supply after the 1N5817 (nominal 8.6 V).
* U1 is specified as TLC2272 (CMOS, input CM to V-) since the 2026-12-31 review; it is simulated with
* the TL072 macromodel (same pinout, gain/THD/frequency response are the same to within the model's
* accuracy); the common-mode limits are datasheet numbers, see ANALOG.md.
* ---------------------------------------------------------------------------
.include models/TL072.301
.model D1N4148 D(IS=4.352E-9 N=1.906 BV=110 IBV=0.0001 RS=0.6458 CJO=7.048E-13 VJ=0.869 M=0.03 FC=0.5 TT=3.48E-9)

.param VRAIL=8.6          ; +9V rail after the series Schottky
.param RSEEDIN=30k        ; Seed audio input impedance (Seed v1.0.5 datasheet, Fig 1.2) - Seed3 unverified
.param RSEEDOUT=100       ; Seed audio output impedance (datasheet Fig 1.7)
.param ROUTSER=100        ; output series resistor R11 (100R per spec; 1k is the on-hand fallback)
.param RLOAD=10k          ; amp input
.param CLOAD=500p         ; long cable

* ---- supply ----------------------------------------------------------------
V9  P9V 0 DC {VRAIL}
V33 P3V3A 0 DC 3.3            ; Seed3 3V3A, clamp reference only (no current in normal use)

* ---- bias references -------------------------------------------------------
* VBIAS_IN ~ 5.15 V : non-inverting input stage sits above mid-rail to keep the
*                     TL072 inputs clear of its negative common-mode limit.
R1  P9V   R1MID   10k
R26 R1MID VDIV_IN 4.7k         ; R1 + R26 = 14.7k top leg (two on-hand values in series)
R2  VDIV_IN 0 22k              ; VDIV_IN = 8.6 * 22/(14.7+22) = 5.155 V
C15 VDIV_IN 0 100u             ; fc = 1/(2*pi*(14.7k||22k)*100u) = 0.18 Hz
XU1B VDIV_IN VBIAS_IN P9V 0 VBIAS_IN TL072    ; follower (U1B)

* VBIAS_OUT = 4.3 V : mid-rail for the inverting output stages (no buffer needed,
*                     their + inputs draw no current)
R14 P9V VBIAS_OUT 22k
R15 VBIAS_OUT 0 22k
C26 VBIAS_OUT 0 100u

* ---- input stage (U1A), jack -> Seed audio in ------------------------------
* JACK_IN is the tip of J1.
R31 JACK_IN 0 1Meg                   ; DC bleed: keeps the tip at 0 V unplugged (plug-in pop fix, review 2026-12-31)
C20 JACK_IN IN1 100n                 ; film, input coupling
R3  IN1 VBIAS_IN 1Meg                ; biases the + input; Zin = R31 || R3 = 500k at audio
R4  IN1 INP 1k                       ; series RF/ESD limit into the JFET gate
XU1A INP FB P9V 0 OUTA TL072
R5  OUTA FB 4.7k                     ; gain = 1 + 4.7k/22k = 1.214
R6  FB VBIAS_IN 22k
C22 OUTA CIN 10u                     ; electrolytic, + at OUTA (5.15 V) side
R7  CIN SEED_IN 1k                   ; current limit into the codec
* The Seed3 pin node is referenced to 3V3A/2 = 1.65 V so that the two clamp diodes sit
* symmetrically +/-2.25 V around the signal (they would clip at -0.6 V if the node were at 0 V).
R8  SEED_IN VMID 100k                ; DC reference for the Seed3 pin (1.65 V), AC load 100k
R16 P3V3A VMID 100k                  ; VMID = 3V3A/2
R17 VMID 0 100k
C27 VMID 0 1u                        ; film; fc = 1/(2*pi*50k*1u) = 3.2 Hz, keeps 3V3A noise off the pin
D4  SEED_IN P3V3A D1N4148            ; clamp to 3V3A (conducts above +3.9 V)
D5  0 SEED_IN D1N4148                ; clamp to AGND (conducts below -0.6 V)
* Seed3 input model: AC-coupled on board (series cap, value not published; 10u assumed),
* then |Z| = 30k to the codec bias, plus a little pin capacitance
CSEEDC SEED_IN SEED_INT 10u
RSEED  SEED_INT 0 {RSEEDIN}
CSEED  SEED_IN 0 100p

* ---- output stage (U2A), Seed audio out -> jack ----------------------------
* SEED_OUT is driven by the codec model (defined in each deck): 100R source, 0 V DC.
C23 OIN SEED_OUT 10u                 ; electrolytic, + at OIN (virtual 4.3 V) side
R9  OIN INN 10k
R10 INN OUTB 10k                     ; gain = -1 (inverting; CM pinned at VBIAS_OUT)
XU2A VBIAS_OUT INN P9V 0 OUTB TL072
R11 OUTB OC {ROUTSER}
C25 OC JACK_OUT 10u                  ; electrolytic, + at OC side
R12 JACK_OUT 0 10k                   ; pull-down: keeps the jack at 0 V DC; 10k (was 100k) so the power-up bias ramp is differentiated away (fc = 1.6 Hz alone, 3.2 Hz with a 10k amp)
