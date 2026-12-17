# ADPLL demonstration website (FYDP D)

The presentation site used in the FYDP D defense. Open `index.html` in a browser (keep the `img/` folder next to it).

Chapters:
1. How a phone locks to a tower, and the five ADPLL blocks step by step.
2. Inside a modern phone: the chips that hold frequency synthesizers (from public teardowns).
3. Why fabricating our own chip is out of budget (TSMC prototype and mask-set costs, with sources).
4. The FYDP C plan: the ADPLL on a Basys 3 (Artix-7) FPGA board.
5. Live demo: a Basys 3 driving a display with lock steps, frequency, phase error, noise, jitter, temperature, tracking bank, waveforms and a Tcl console.
6. Control bar: Approach 1 / 2 / 3, ML Learning Layer ON / OFF, reset and relock, program board, drift test, and the nine PVT parameters of the 100-sample test.
7. Approach details: overview, marked RTL schematic, block descriptions, and Tcl console results metric by metric.

The live demo is a visualization of the planned FYDP C hardware. It replays the lock steps, timings and results of our Vivado simulations; no board is connected.
