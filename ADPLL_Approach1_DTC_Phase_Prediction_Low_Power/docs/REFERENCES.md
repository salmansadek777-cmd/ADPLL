# References (numbering follows the FYDP slide deck, slide 18; [22]-[23] added here)

[4]  B. Kang, Y. Kim, H. Son, S. Kim, "0.055 mm2 triple-loop wideband fractional-N ADPLL for
     1.9-6.1 GHz tuning," Electronics, vol. 13, 2024.  (Approach 2 - used only for the comparison)

[8]  N. Yan, L. Ma, Y. Xu, S. Chen, X. Liu, J. Xiang and H. Min, "A Low Power All-Digital PLL
     With -40dBc In-Band Fractional Spur Suppression for NB-IoT Applications," IEEE Access, vol. 7, pp. 7897-7904,
     2019, doi: 10.1109/ACCESS.2018.2890073.  **Main source of Approach 1** (read in full:
     architecture, MSLC, OTW_C prediction eq.(5), DTC/TDC, dither, all target numbers).
     https://doi.org/10.1109/ACCESS.2018.2890073 (open access)

[9]  J. Zhuang and R. B. Staszewski, "A low-power all-digital PLL architecture based on phase
     prediction," in Proc. IEEE Int. Conf. Electronics, Circuits and Systems (ICECS), Dec. 2012,
     pp. 797-800.
     Not accessible to us: used through its abstract and through the description in [8].
     Principle used: predict the divider/reference edge from the fractional accumulator and
     let the TDC measure only the residual.

[10] D. C. Lee et al., "Low power all-digital PLL with power optimized digitally controlled
     oscillator," EDSSC, 2010.  (Cited in the DCO model comment: DCO power ~ frequency.)

[12] G. Yu, Y. Wang, H. Yang, H. Wang, "Fast-locking ADPLL with DCO tuning word estimating and
     presetting," IET Circuits, Devices & Systems, vol. 4, 2010.  (Same OTW-presetting idea as
     the coarse OTW predictor of [8].)

[22] J. Zhuang and R. B. Staszewski, "Gain estimation of a digital-to-time converter for
     phase-prediction all-digital PLL," in Proc. European Conf. Circuit Theory and Design
     (ECCTD), Sep. 2013, pp. 1-4 (reference [14] of [8]).
     Not accessible to us: used through the description in [8] Sec.II-C / Fig.8.

[23] R. B. Staszewski and P. T. Balsara, "All-digital PLL with ultra fast settling," IEEE Trans.
     Circuits Syst. II, vol. 54, no. 2, pp. 181-185, Feb. 2007 (reference [6] of [8]): gear
     shifting of the loop-filter gains without a jump of the tuning word.

Everything not covered by these sources (gear bandwidths, IIR coefficients, LMS form, lock
detector, ΣΔ offset/LFSR, noise-model values) is our own design decision and is listed in
LIMITATIONS_AND_DEVIATIONS.md.
