# Task-Modulated Functional Connectivity (TMFC) toolbox

![GitHub License](https://img.shields.io/github/license/Masharipov/TMFC_toolbox)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.17177018.svg)](https://doi.org/10.5281/zenodo.17177018)

<img src="illustrations/TMFC_toolbox.png" alt="Overview of the TMFC toolbox">

**TMFC** is a MATLAB toolbox for SPM12/SPM25 for whole-brain task-modulated functional connectivity analysis of fMRI data. It provides a graphical user interface (GUI) and a command-line interface (CLI) for estimating connectivity, comparing experimental conditions, and performing group-level statistical inference.

The toolbox is under active development. Questions, suggestions, and contributions are welcome.

## Key features

- **Generalized psychophysiological interactions (gPPI)** with deconvolution.
- **gPPI-FIR** with flexible modeling of task-evoked responses using finite impulse response (FIR) basis functions.
- **Beta-series correlation based on least-squares separate regression (BSC-LSS)** with optional beta scrubbing.
- **Background functional connectivity (BGFC)** after FIR task regression.
- **ROI-to-ROI and seed-to-voxel analysis** for gPPI, gPPI-FIR, and BSC-LSS; ROI-to-ROI analysis for BGFC.
- Multiple ROI sets, atlas-based and subject-specific ROI definitions.
- **TMFC denoise** for nuisance regression and robust weighted least squares (rWLS), including MNI and individual-space workflows.
- **TMFC statistics** for edge-wise and network-level inference on connectivity matrices, including Network-Based Statistics (**NBS**) and Threshold-Free Network-Based Statistics (**TFNBS**).
- Optimized internal GLM estimation, adaptive parallelization, memory-aware computation, and continuation of interrupted analyses.
- Scripted batch processing and non-interactive computation on workstations and HPC systems.

## Installation

1. Install MATLAB and [SPM12 or SPM25](https://www.fil.ion.ucl.ac.uk/spm/).
2. Download the toolbox from [GitHub Releases](https://github.com/Masharipov/TMFC_toolbox/releases).
3. Add SPM to the MATLAB path, and add the TMFC toolbox folder **with its subfolders** (Home > Set Path > Add with Subfolders).
4. Enter `TMFC` in the MATLAB Command Window to open the GUI, or run one of the scripts in the [examples](examples) folder.

Parallel computation requires MATLAB Parallel Computing Toolbox. Sequential computation is also supported. MATLAB R2021b with SPM25 was used extensively during development and validation of v1.9.8; compatibility with older MATLAB releases may depend on the selected workflow.

Avoid keeping multiple versions of TMFC or duplicate copies of its functions on the MATLAB path.

## Input data

TMFC uses estimated first-level SPM GLMs (`SPM.mat` files), their associated functional images and model outputs, and a set of regions of interest (ROIs). The original GLMs are typically those used for conventional task activation analysis.

- **Subjects and sessions:** select subject folders and the corresponding first-level GLMs. Strict session mode preserves session-specific conditions and requires matching session organization across subjects. Repeated session mode supports repeated conditions across runs, including different numbers of runs across subjects.
- **ROI definitions:** common binary masks, subject-specific binary masks, fixed spheres, or individually positioned spheres within fixed spheres or binary masks. Several ROI sets can be maintained in the same project.
- **Data coverage:** for common-space ROI sets, masks are restricted to voxels with valid data across subjects. Empty ROIs are excluded, and heavily cropped ROIs can be removed.
- **Individual space:** use anatomically corresponding subject-specific binary masks in each subject's functional space, with consistent ROI identities and ordering. For multi-subject individual-space analysis, use ROI-to-ROI connectivity. Group-level seed-to-voxel inference requires spatially corresponding images in a common space.

If the GLM or functional data have been moved after estimation, update the paths stored in `SPM.mat` using **Tools > Change paths**. Check that the referenced files are accessible before starting analysis.

## Quick start: graphical user interface

```matlab
TMFC
```

<p align="center">
<img src="illustrations/00_Main_GUI.PNG" width="400" alt="Main TMFC window">
</p>

1. Open **Settings** and select the analysis type (ROI-to-ROI, seed-to-voxel, or both), computation mode, and memory settings.
2. Click **Subjects**, select the subject folders and first-level SPM GLMs, and specify a project folder.
3. Click **ROI set** to define the regions of interest.
4. Run the required analysis stages (see the workflow below) and select the conditions of interest.
5. Define connectivity contrasts. Use **Statistics** for *group-level **ROI-to-ROI** inference* and **Results** to inspect saved statistical results. For *group-level **seed-to-voxel** inference*, use SPM.
6. Save the project. Reopen it to continue unfinished analyses or calculate additional contrasts and ROI sets.

## Analysis workflow

<p align="center">
<img src="illustrations/00_TMFC_toolbox_functions.png" alt="TMFC analysis workflow">
</p>

### Generalized psychophysiological interactions (gPPI)

The gPPI workflow consists of VOI extraction, PPI computation, and gPPI model estimation.

**VOI extraction.** The toolbox uses an SPM-compatible procedure to extract the first eigenvariate from each seed ROI after adjustment for effects of no interest, whitening, and high-pass filtering. The corresponding unwhitened and unfiltered adjusted ROI signal is also retained.

**PPI computation.** PPI terms are calculated using the deconvolution approach of [Gitelman et al. (2003)](https://doi.org/10.1016/S1053-8119(03)00058-2). Mean centering can be enabled or disabled (see [Di et al., 2017](https://doi.org/10.1002/hbm.23413) and [Masharipov et al., 2024](https://doi.org/10.1038/s42003-024-07088-3)).

**Prewhitening.** Inverse whitening has been deprecated since v1.9.0. During deconvolution, the same whitening transform is applied to the seed signal and the deconvolution matrix. During gPPI model estimation, the physiological regressor is derived from unwhitened and unfiltered BOLD data adjusted for effects of no interest, thereby avoiding double whitening (see [Masharipov & Kireev, 2026](https://doi.org/10.1162/IMAG.a.1431)).

**gPPI estimation.** The toolbox estimates condition-specific interaction effects and provides seed-to-voxel contrast images and asymmetric or symmetrized ROI-to-ROI matrices, depending on the selected analysis type. Symmetrization averages the two directional estimates for each ROI pair.

### gPPI-FIR

Task-evoked co-activations can spuriously inflate functional connectivity estimates (see [Cole et al., 2019](https://doi.org/10.1016/j.neuroimage.2018.12.054) and [Masharipov et al., 2024](https://doi.org/10.1038/s42003-024-07088-3)).

The gPPI-FIR model uses FIR basis functions instead of the conventional HRF basis to model task-evoked responses. This allows more flexible modeling of activation time courses. Select the FIR window length and number of bins according to the experimental design. gPPI-FIR uses the VOI and PPI stages and does not require a separate FIR task regression step.

### Beta-series correlation (BSC-LSS)

Run **LSS GLM** to estimate trial-wise beta images for the selected conditions, then run **BSC LSS** to extract beta series and calculate connectivity. ROI beta series can be summarized using the mean or first eigenvariate. 

Optional **beta scrubbing** excludes trials affected by excessive head motion according to user-defined criteria and can substantially improve the sensitivity and specificity of BSC-based TMFC estimates ([Masharipov et al., 2026](https://doi.org/10.1162/netn.a.605)).

Connectivity is expressed as Fisher z-transformed Pearson correlation coefficients. Default contrasts represent condition-specific connectivity; custom contrasts can compare connectivity between conditions. For example, weights `[1 -1]` compare the first and second selected conditions. A condition-specific BSC estimate is not a difference relative to an implicit baseline.

LSS regression can be reused for multiple ROI sets without re-estimating trial-wise betas.

### FIR task regression and background functional connectivity (BGFC)

FIR task regression models task-evoked responses using a flexible basis set. BGFC estimates ROI-to-ROI correlations from the residual time series after task regression, rather than condition-specific modulation of connectivity.

Residual NIfTI images are optional (`write_residuals = 0` by default). BGFC can reconstruct the required residual time series directly from the estimated FIR GLM, avoiding the need to store whole-brain residual images on disk.

## Computational settings and batch processing

The toolbox uses internal GLM estimation routines, selective estimation of required parameters, data caching and streaming, and adaptive parallelization to reduce computation time and memory overhead.

Key project settings include:

| Setting | Description |
| --- | --- |
| `tmfc.defaults.analysis` | `1`: ROI-to-ROI and seed-to-voxel; `2`: ROI-to-ROI; `3`: seed-to-voxel (where supported). |
| `tmfc.defaults.parallel` | `0`: sequential computation; `1`: enable adaptive parallel computation. |
| `tmfc.defaults.nWorkers` | Requested number of parallel workers. The active number depends on the workload and available pool. |
| `tmfc.defaults.maxmem` | Memory budget in bytes for computational routines (e.g., `2^32` for 4 GiB). This is not a strict limit on total MATLAB memory consumption. |
| `tmfc.defaults.ufp` | SPM non-sphericity estimation threshold; `0.001` is the standard SPM default. |
| `tmfc.defaults.headless` | Enable non-interactive computation with fully specified inputs. |

The computational routines support processing selected subjects, including ranges and explicit subject lists. Interrupted analyses can be continued using the existing project and completed outputs. Keep scientific settings unchanged when resuming an analysis.

For automated analysis, edit the settings in [TMFC_02_batch_example.m](examples/TMFC_02_batch_example.m). The script supports stage selection, subject selection, project saving, and resuming existing projects. It can be run in MATLAB or with the MATLAB `-batch` option on systems that support it. Configure SPM and TMFC paths before launching a batch job. Avoid concurrent jobs writing to the same project files.

## Usage examples

The [examples](examples) folder contains scripts for simulated and empirical fMRI data, interactive analysis, automated batch processing, and statistical inference.

| Script | Description |
| --- | --- |
| [TMFC_01_usage_example.m](examples/TMFC_01_usage_example.m) | Comprehensive analysis of simulated fMRI data, including data preparation, first-level GLMs, connectivity estimation, contrasts, and group-level results. |
| [TMFC_02_batch_example.m](examples/TMFC_02_batch_example.m) | Automated, non-interactive analysis of existing estimated SPM GLMs. |
| [TMFC_03_quickstart.m](examples/TMFC_03_quickstart.m) | Interactive introduction to the programmatic interface using existing SPM GLMs. |
| [TMFC_04_Seed_to_ROI_example.m](examples/TMFC_04_Seed_to_ROI_example.m) | Seed-to-ROI group-level statistical inference using connectivity matrices. |
| [TMFC_05_auditory_example.m](examples/TMFC_05_auditory_example.m) | Empirical auditory block-design fMRI data, including preprocessing, denoising, and ROI-to-ROI connectivity analysis. |
| [TMFC_06_facerep_example.m](examples/TMFC_06_facerep_example.m) | Empirical face repetition event-related fMRI data, including preprocessing, denoising, and ROI-to-ROI connectivity analysis. |

### Simulated data

The simulated dataset contains BOLD time series for 100 subjects and 100 ROIs in an event-related design with two conditions (TaskA and TaskB), 40 events per condition, 1 s event duration, a random 4–8 s interstimulus interval, and a TR of 2 s. The default usage example selects 20 subjects to reduce computation time. Each simulated voxel represents one ROI.

The simulation procedure is described in [Masharipov et al. (2024)](https://doi.org/10.1038/s42003-024-07088-3) and the [TMFC simulations repository](https://github.com/IHB-IBR-department/TMFC_simulations).

### Empirical data

The auditory and face repetition examples use publicly available SPM example datasets and prepare the data in a user-selected working folder. Both demonstrate ROI-to-ROI analysis using the Seitzman 300-ROI atlas supplied with the toolbox.

## Statistical inference

**Seed-to-voxel:** use the generated contrast images in SPM12/SPM25 for second-level voxel-wise inference.

**ROI-to-ROI:** use `TMFC_statistics` or the corresponding GUI to analyze subject-level connectivity matrices. Available approaches include edge-wise parametric and non-parametric inference, multiple-comparison correction, NBS, and TFNBS.

The following figures illustrate group-level edge-wise inference with FDR correction for the TaskA versus TaskB contrast in the simulated dataset.

**BSC-LSS**

<p align="center">
<img src="illustrations/04_BSC_LSS_results.png" alt="BSC-LSS results on simulated data">
</p>

**gPPI-FIR**

<p align="center">
<img src="illustrations/07_gPPI_FIR_results.png" alt="gPPI-FIR results on simulated data">
</p>

These illustrations show example outputs rather than a quantitative comparison of methods or a validation benchmark for v1.9.8.

## TMFC denoise

TMFC denoise adds nuisance regressors to first-level SPM models for subsequent connectivity analysis. It supports head motion regressors, FD/DVARS, aCompCor, global signal regression, white matter and CSF signal regression, spike regression, and robust weighted least squares.

Open **Tools > Denoise** in the main TMFC window or enter `TMFC_denoise` in MATLAB. Select the subjects and denoising settings. Updated GLMs are saved separately in `TMFC_denoise` subfolders; select these updated `SPM.mat` files for subsequent TMFC analysis.

<p align="center">
<img src="illustrations/TMFC_denoise_results.PNG" width="700" alt="Example FD and DVARS quality control results">
</p>

Denoising supports both MNI and individual space, provided the input functional and anatomical data are appropriately aligned. See the [TMFC denoise repository](https://github.com/IHB-IBR-department/TMFC_denoise) and its [documentation](https://tmfc-denoise.readthedocs.io) for details.

## Documentation and support

- [Usage examples](examples): executable MATLAB scripts.
- [GitHub Releases](https://github.com/Masharipov/TMFC_toolbox/releases): version-specific changes and release notes.
- [GitHub Issues](https://github.com/Masharipov/TMFC_toolbox/issues): bug reports, questions, and feature requests.

LSS and BSC after FIR task regression are no longer part of the supported workflow in v1.9.8. FIR task regression, BGFC, and gPPI-FIR remain available. When updating from an earlier version, retain a backup of existing projects. Methodological corrections in newer versions may affect numerical results; see the release notes for details.

## Roadmap

- Python implementation of the TMFC toolbox.
- Comprehensive user documentation on Read the Docs.
- Extended group-level statistical inference, including ANOVA.

## Citation

If you use **TMFC toolbox**, please cite the following publications:

- Masharipov, R., Knyazeva, I., Korotkov, A., Cherednichenko, D., & Kireev, M. (2024). Comparison of whole-brain task-modulated functional connectivity methods for fMRI task connectomics. *Communications Biology, 7*, 1402. [DOI](https://doi.org/10.1038/s42003-024-07088-3)

- Masharipov, R., & Kireev, M. (2026). Revisiting prewhitening in psychophysiological interaction analysis: A note on whitening inversion and double prewhitening: Comment on He et al. *Imaging Neuroscience, 4*. [DOI](https://doi.org/10.1162/IMAG.a.1431)

If you use **TMFC denoise**, please cite the following publication:

- Masharipov, R., Ireddy, A., Didur, M., Cherednichenko, D., & Kireev, M. (2026). Denoising for task-modulated functional connectivity: Current practices, empirical benchmarking, and an SPM toolbox. *Network Neuroscience*, 1–35. [DOI](https://doi.org/10.1162/netn.a.605)

## License

TMFC toolbox is distributed under the [GNU General Public License v3.0](LICENSE).
