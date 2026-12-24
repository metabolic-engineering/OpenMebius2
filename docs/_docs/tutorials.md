---
title: Tutorials
author: Tatsumi Imada
date: 2025-10-03
category: Jekyll
layout: post
toc:
    enabled: true
---

# Before you start
Pre-analyzed example data can be found in the ```tutorials``` folder of the [GitHub repository](https://github.com/metabolic-engineering/OpenMebius2).
Before we analyze your own data, you can try to reproduce the results of these examples to get familiar with the workflow of OpenMebius2.

# Installation
1. Go to the [GitHub repository](https://github.com/metabolic-engineering/OpenMebius2) and download the repository as a ZIP file by clicking the green ```Code``` button and selecting ```Download ZIP```. If you are familiar with Git, you can also clone the repository by using the following command:
    ```bash
    git clone https://github.com/metabolic-engineering/OpenMebius2.git
    ```

{: align="center"}
![download_zip](../../assets/images_tutorials/result_sample_0.png)

2. Unzip the downloaded ZIP file and navigate to the ```OpenMebius2/installer``` folder. This folder contains the installer for OpenMebius2. Click the installer file (depending on your operating system) to install OpenMebius2 on your computer (administrative privileges may be required). 
3. Start OpenMebius2 program by double-clicking the OpenMebius2 icon on your desktop or in your applications folder.

# Opening example projects
1. Start OpenMebius2 program.
2. Click the ```Browse``` button in the ```Project``` field on the top left of the window.

{: align="center"}
![browse_project](../../assets/images_tutorials/result_sample_1.png)

1. Navigate to the ```tutorials/ecoli``` folder in the unzipped ```OpenMebius2``` directory. Click the ```Select Folder``` button to open the example project.

{: align="center"}
<img src="../../assets/images_tutorials/result_sample_2.png" alt="open_project" width="640"/>

4. Click the ```Load``` button to load the example project.

{: align="center"}
![load_project](../../assets/images_tutorials/result_sample_3.png)

5. The example project is now loaded, and you can select ```Result``` tab to view the analysis results.

{: align="center"}
<img src="../../assets/images_tutorials/result_sample_4.png" alt="result_tab" width="640"/>

1. By clicking the desired row in the result table, you can view fluxes and upper/lower bounds calculated by flux variability analysis (FVA).

{: align="center"}
<img src="../../assets/images_tutorials/result_sample_5.png" alt="fva_result" width="640"/>
<img src="../../assets/images_tutorials/result_sample_6.png" alt="flux_map" width="640"/>

In **Result > Overview**, select a result and choose **Sankey (Flux)** or
**Sankey (Carbon)** from **Subplot type** to display boundary flows in the
lower-right plot. External metabolites (`Subs_`) flow into or out of
**Metabolism** according to the signed reaction flux; biomass is shown as a
separate flow. Each ribbon displays its value.

- **Sankey (Flux)** uses absolute best-fit exchange fluxes in mmol gDCW⁻¹ h⁻¹
  and biomass growth in h⁻¹. These quantities have different units; their
  numerical values determine ribbon widths.
- **Sankey (Carbon)** converts exchange fluxes using metabolite carbon counts
  and growth using the biomass precursor composition, giving a common scale
  of mmol C gDCW⁻¹ h⁻¹. This conversion uses the currently loaded model;
  missing carbon or biomass information, or mismatched reaction definitions,
  produces an explanatory message instead of a diagram.

Both choices use the unrounded best-fit result, independent of the table's
relative-flux display. Zero flows are omitted. No balancing flows are added
when incoming and outgoing totals differ. The selection is retained when
switching results or selecting a reaction; other subplot choices remain available.

1. Choose the ```Details``` item in the drop-down menu on the top of the result table to view simulated and measured mass distribution vectors (MDVs) for each metabolite.

{: align="center"}
<img src="../../assets/images_tutorials/result_sample_7.png" alt="detailed_result" width="640"/>

1. You can compare fluxes of different results by selecting multiple rows in the result table while holding the ```Ctrl``` key (or ```Cmd``` key on Mac) and clicking the ```Comparison``` button above the table.

{: align="center"}
<img src="../../assets/images_tutorials/result_sample_8.png" alt="compare_fluxes" width="640"/>

1. You can also visualize flux maps on the right side of the window.
 
{: align="center"}
<img src="../../assets/images_tutorials/result_sample_9.png" alt="flux_map_visualization" width="640"/>

# Create a new project
1. Start OpenMebius2 program.
2. Click the ```Browse``` button in the ```Template Model``` field on the bottom left of the window.

{: align="center"}
![browse_template_model](../../assets/images_tutorials/template_model0.png)

3. Navigate to the ```model``` folder in the unzipped ```OpenMebius2``` directory. Click the ```Select Folder``` button to select the template model.

{: align="center"}
<img src="../../assets/images_tutorials/template_model1.png" alt="select_template_model" width="640"/>

4. Click the ```Load``` button to load the template model.

{: align="center"}
<img src="../../assets/images_tutorials/template_model2.png" alt="load_template_model" width="640"/>

5. After loading the template model, click the ```Create project from template model``` button to create a new project.

{: align="center"}
<img src="../../assets/images_tutorials/template_model3.png" alt="new_project_button" width="640"/>

1. In the dialog that appears, enter the project name. Then click the ```OK``` button.

{: align="center"}
<img src="../../assets/images_tutorials/template_model4.png" alt="create_new_project" width="640"/>

7. Select the folder where you want to save the new project and click the ```Select Folder``` button.

{: align="center"}
<img src="../../assets/images_tutorials/template_model5.png" alt="select_new_project_folder" width="640"/>

8. Wait a moment while the new project is being created. The indicator icon on the model will turn green when the process is complete.

{: align="center"}
<img src="../../assets/images_tutorials/template_model6.png" alt="creating_new_project" width="640"/>

8. The new project is now created and loaded. You can start customizing the model, adding experimental data, and performing analysis.

{: align="center"}
<img src="../../assets/images_tutorials/template_model7.png" alt="new_project_loaded" width="640"/>

# Importing template data
This section continues from [Create a new project](#create-a-new-project): a new project created from the ```Escherichia coli``` template model is loaded.
Here, the mass spectrometry (MS) data of wild-type *E. coli* cultured with \[1-<sup>13</sup>C\]glucose (```dataset/WT_ecoli.xlsx``` in the unzipped ```OpenMebius2``` directory) is imported into the project.
The structure of the experiment workbook is described in [Data format](format.md).

1. Select the ```Experiment``` tab.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_0.png" alt="experiment_tab" width="640"/>

{: start="2"}
2. Click the ```Import data``` button.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_1.png" alt="import_data_button" width="640"/>

{: start="3"}
3. Navigate to the ```dataset``` folder in the unzipped ```OpenMebius2``` directory, select ```WT_ecoli.xlsx```, and click the ```Open``` button. You can select multiple files to import several experiments at once. The workbook is copied to the ```experiments``` folder of the project, and its file name (without the extension) is used as the experiment name.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_2.png" alt="select_experiment_file" width="640"/>

{: start="4"}
4. The imported experiment is added to the table as a row (```WT_ecoli```). Enter the specific growth rate ```mu``` (h<sup>-1</sup>) and the optical densities at the start of labeling (```ODi```) and at sampling (```ODf```) by double-clicking each cell. For this example, enter ```mu = 0.6345```, ```ODi = 0```, and ```ODf = 1```. Then click the ```Save``` button.
    - The ratio ```ODi/ODf``` is used to correct the MDVs for the unlabeled biomass that existed before the tracer was added. ```ODi = 0``` means that all biomass was synthesized after the start of labeling.
    - The table on the right shows the biomass composition (```Precursor``` and ```Biomass```) defined in the template model.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_3.png" alt="experiment_information" width="640"/>

# 13C-metabolic flux analysis (13C-MFA)
This section continues from [Importing template data](#importing-template-data) and estimates the metabolic fluxes of the ```WT_ecoli``` experiment.

## Setting substrates and tracers
1. Select the ```Tracer``` tab. The left table contains the measured fluxes of the reactions that exchange the substrate metabolites (```Subs_```) with the metabolic network, and the right table contains the labeling pattern of each substrate metabolite.
2. Double-click the cells of the left table and enter the measured fluxes (mmol gDCW<sup>-1</sup> h<sup>-1</sup>): ```Subs_Glc = 8.2066``` (glucose uptake, reaction ```r1```) and ```Subs_Ace = 3.6405``` (acetate excretion, reaction ```r28```). Leave ```NaN``` for ```Subs_CO2``` and ```Subs_THF``` so that their fluxes are estimated without a measured value.
3. Double-click the ```Subs_Glc``` cell of the right table to open the ```Tracer selection config``` window. Check ```[1]Glc```, enter ```1``` in ```Ratio```, and click the ```Save``` button. The isotopic purity of each tracer (99 % for ```[1]Glc```) is defined in the ```label.json``` file of the model (see [Data format](format.md)).
    - To use a mixture of tracers, check ```Allow multiple tracer pattern for one substrate```, select the tracers, and enter ratios that sum to 1.
    - Tracers that are not listed can be defined with the ```Config``` button of the ```Tracer``` tab.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_4.png" alt="tracer_selection_config" width="640"/>

{: start="4"}
4. In the same way, select the unlabeled patterns for the other substrates with ratio ```1```: ```12C2``` for ```Subs_Ace```, and ```12C1``` for ```Subs_CO2``` and ```Subs_THF```. Each cell shows the selected tracer and its ratio (e.g., ```[1]Glc~1```). Scroll the table to the right to see all substrates. Then click the ```Save``` button.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_5.png" alt="tracer_settings" width="640"/>

## Calculating MDVs

{: start="5"}
5. Select the ```Experiment``` tab again and click the ```Calculate``` button. Mass distribution vectors (MDVs) are calculated from the MS data, corrected for natural isotopes and for the unlabeled biomass (```ODi/ODf```). When the calculation is finished, ```MDV-derived tables have been updated successfully.``` is shown in the log.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_6.png" alt="calculate_mdv" width="640"/>

## Running 13C-MFA

{: start="6"}
6. Select the ```Run``` tab and click the ```Auto``` button. A batch, the unit of calculation, is created for each experiment.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_7.png" alt="auto_batch" width="640"/>

{: start="7"}
7. (Optional) Select the batch and click the ```Config``` button to change the calculation settings. ```Iteration times for calculation``` is the number of optimizations started from different initial flux distributions; the best fit among them is reported as the result. ```Parallel workers``` is limited to the number of CPU cores of your computer. The default settings are used in this tutorial. Click the ```Close``` button.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_8.png" alt="batch_config" width="640"/>

{: start="8"}
8. Select the batch and click the ```Run``` button.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_9.png" alt="run_batch" width="640"/>

{: start="9"}
9. The progress is shown at the bottom left of the window. With the default settings, the calculation took about 9 minutes on a laptop with 8 CPU cores. To stop the calculation, click the ```Cancel``` button.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_10.png" alt="running_batch" width="640"/>

{: start="10"}
10. When the calculation is finished, a check mark is shown next to the batch ID, and the log shows the elapsed time and the minimum residual sum of squares (RSS) as ```Flux calculation completed (Elapsed time: ..., RSS: ...)```. The result is saved in the ```results``` folder of the project.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_11.png" alt="batch_completed" width="640"/>

## Checking the result

{: start="11"}
11. Select the ```Result``` tab and click the row of the result. The estimated fluxes are shown in the table and on the metabolic pathway map, and the RSS values of all optimizations are shown as a histogram with the threshold of the chi-square test at the lower right. The RSS in the result table is shown in green when the result passes the chi-square test. See [Opening example projects](#opening-example-projects) for the other views of the result, such as flux variability, measured and simulated MDVs, and comparison of results.

{: align="center"}
<img src="../../assets/images_tutorials/mfa_12.png" alt="mfa_result" width="800"/>

# Instationary-MFA (INST-MFA)

## Recover known fluxes from synthetic TCA measurements

In **Project**, use **Browse** to select `tutorial/TCA (INST-MFA2)`
and click **Load**. This project uses the same
model, label definitions, fixed pools and 17 sampling times as
`tutorial/TCA (INST-MFA)`. Both time courses were simulated from one
known flux vector. Each uses the four fragment names from the model,
including the spelling `Asparate`.

1. In **Result**, select **TCA synthetic - Exact**. Compare the estimates
   to `reference/fluxes.csv`. The weighted RSS should be near zero because
   the generating model and the fitted model coincide.
2. Select **TCA synthetic - Noisy**. Compare the measured and fitted
   values at the same time and mass shift in `reference/mdv.csv`.
   Measurement noise can change estimates even when the RSS is acceptable.
3. In **Run**, duplicate one batch with **Duplicate this batch**. Inspect
   **Config → INST-MFA** for the time order and pool sizes. Select
   **INST Fisher** in **Optimization** and run the duplicate. Each batch
   must contain 17 workbooks from one series in ascending time order.
4. In `reference/directional-fluxes.csv`, compare `r11` and `r11_rev`
   separately with their difference in `reference/fluxes.csv`. Large
   uncertainty in the exchange rate can coexist with a well-fitted net rate.

In the saved example, Exact has a weighted RSS of 2.75 × 10⁻¹³.
Noisy has an RSS of 321.58, below the nominal 95% threshold of 361.65.
The net rate of `r11` is −1.64917, close to its generating value of
−1.65, even though `r11_rev` reaches its upper bound of 1000.
The project README walks through an individual MDV at 5 seconds.

The MS sheets include natural isotope contributions. Select **Skew method**
if recalculating MDVs. The [MATLAB example](matlab-api.md#generate-synthetic-tca-measurements)
rebuilds both series in a new directory.

## Recover known fluxes from synthetic E. coli measurements

In **Project**, use **Browse** to select `tutorial/ecoli (INST-MFA)`
and click **Load**. This project reuses the model, tracer, growth rate
and uptake rates of `tutorial/ecoli` (`WT_ecoli`). The generating flux
is the distributed steady-state fit with each exchange rate capped at 10.
Pool sizes for all 24 metabolites are assumed values, and 14 sampling
times run from 0 to 120 seconds. The amino-acid fragments map directly
to precursor EMUs, so the simulated MDVs behave like free precursor pools.

Compare **E. coli synthetic - Exact** and **E. coli synthetic - Noisy**
with `reference/fluxes.csv` as in the TCA example. In the saved example,
Exact has a weighted RSS of 2.79 × 10⁻¹¹. Noisy has an RSS of 776.96,
below the nominal 95% threshold of 1481.97. Its largest net-rate error
is in malic enzyme `r17`, 2.32667 against a generating value of 1.83615.
Even without noise the exchange of `r30` is not identifiable, because no
measured fragment receives carbon from `THF_in`. The project README
follows the time course in more detail. The
[MATLAB example](matlab-api.md#generate-synthetic-e-coli-measurements)
rebuilds both series in a new directory.

# Evaluation of confidence intervals

## Grid search method

For the TCA time course, duplicate the **Noisy** batch and keep INST-MFA
enabled. Choose **INST Fisher**, **INST Adjoint** or **INST Collocation**
under **Optimization**. Check **Calculate confidence intervals of fluxes**
and select **Grid search** under **Algorithm for CI calculation**.
Start with one reaction such as `r8` and one trial per grid point.
Each trial refits the other rates across all measurement times.
After the run, inspect the RSS profile and the flux limits in **Result**.
For a reversible reaction, the profile reports the forward rate minus
the reverse rate.

To adjust the numerical settings for a new fit and its Grid search,
open **Config → Optimization** and select an INST solver. If you inherited
a completed fit, use **General → INST refit** to change only the Grid
search refits. When a mesh exceeds the step limit, raise **Max integration
steps** under **Time integration** to cover the count in the error message.
For example, a mesh requiring 34,288 steps fits within a limit of 65,536.
Keep **Integration tolerance** unchanged to retain the same accuracy target.

## Monte-Carlo method

# Label pattern optimization

# Label suggestion
