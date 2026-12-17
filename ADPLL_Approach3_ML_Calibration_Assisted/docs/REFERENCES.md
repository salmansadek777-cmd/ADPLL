# References

Numbers [1] - [21] are the reference list of the group's slide deck (slide 18), so the
numbers match the slides. [22] onward are the additional papers used for this design.

Used for Approach 3:

* [1] R. B. Staszewski and P. T. Balsara, "Phase-domain all-digital phase-locked loop,"
  IEEE Trans. Circuits Syst. II, vol. 52, no. 3, pp. 159-163, Mar. 2005.
  -> phase-domain structure: reference phase accumulator, DCO edge counter + TDC fractional
  phase, PVT / acquisition / tracking DCO banks, period normalisation of the TDC.
* [6] R. Mina, C. Jabbour, G. E. Sakr, "A review of machine learning techniques in analog
  integrated circuit design automation," Electronics, vol. 11, no. 3, 2022.
  -> ML-based modelling and calibration of analog blocks (slide 13 concept).
* [7] K. G. Liakos, F. Plessas, "Analog design and machine learning: a review,"
  Electronics, vol. 14, no. 17, 2025.
  -> ML-based monitoring / calibration against PVT and drift (slide 13 concept).
* [13] S. Xu et al., "Two-stage nonlinearity correction for FMCW laser ranging (data-driven +
  principle-based)," Photonics, vol. 12, 2025.
  -> idea of combining a learned (data-driven) model with a physics-based model, used here
  for the DCO predictor (physics: linear banks; learned: process/temperature/supply terms).
* [22] R. B. Staszewski et al., "All-digital TX frequency synthesizer and discrete-time
  receiver for Bluetooth radio in 130-nm CMOS," IEEE J. Solid-State Circuits, vol. 39, no. 12,
  pp. 2278-2291, Dec. 2004. DOI 10.1109/JSSC.2004.836345.
  https://users.ece.utexas.edu/~adnan/comm-08/bluetooth-jssc-04.pdf
  -> DCO banks, gear shifting of the loop filter, TDC period normalisation.
* [23] C. Rong, J. Paramesh, L. R. Carley, "A deep reinforcement learning framework for
  high-dimensional circuit linearization," IEEE Trans. Circuits Syst. II, 2022.
  DOI 10.1109/TCSII.2022.3183156. https://par.nsf.gov/servlets/purl/10359546
  -> reinforcement learning choosing calibration settings of a circuit (RL filter controller).
* [24] M. Mercandelli, L. Bertulessi, C. Samori, S. Levantino, "A digital PLL with multi-tap
  LMS-based bandwidth control," IEEE Solid-State Circuits Letters, 2022.
  DOI 10.1109/LSSC.2022.3173425.
  https://re.public.polimi.it/bitstream/11311/1214729/1/A_Digital_PLL_with_Multi-tap_LMS-based_Bandwidth_Control.pdf
  -> on-chip adaptation of the loop bandwidth / loop gain (learned G_T, RL gear choice).
* [25] P. Chen, X. Huang, R. B. Staszewski, "Fractional spur suppression in all-digital
  phase-locked loops," Proc. IEEE ISCAS, 2015.
  https://researchrepository.ucd.ie/rest/bitstreams/21160/retrieve
  -> background LMS gain calibration by decorrelating the phase error from the fractional
  phase (TDC fine-gain coefficient r_corr).
* [26] S. Levantino, G. Marzin, C. Samori, "An adaptive pre-distortion technique to mitigate
  the DTC nonlinearity in digital PLLs," IEEE J. Solid-State Circuits, vol. 49, no. 8, 2014.
  https://re.public.polimi.it/bitstream/11311/800332/3/JSSC_Aug_11311-800332_Levantino.pdf
  -> LMS learning of a polynomial (bow) non-linearity coefficient (TDC linearity term a2).

What is new here (not taken from a paper): the combination of all five ML blocks around one
core, the model-based (Newton) acquisition, the hitless validate/commit/rollback recalibration,
and the 100-sample PVT + drift verification with an ML-off ablation.
