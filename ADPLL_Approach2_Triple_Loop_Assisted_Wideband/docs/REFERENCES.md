# Source of the architecture

B. Kang, Y. Kim, H. Son, S. Kim, "0.055 mm2 triple-loop wideband fractional-N ADPLL for
1.9-6.1 GHz tuning," Electronics, vol. 13, 2024.

The block structure (AFC -> CAPLL -> SSPLL, DTC-assisted sub-sampling loop) follows this
work. The RTL, loop gains, phase-shifting implementation, behavioural models, testbenches
and measurement methods are our own (see LIMITATIONS_AND_DEVIATIONS.md).
