# CONFIGURATION

The configuration must be a UTF-8 JSON file containing a single object.

Throughout this document:

* `T` denotes the number of observations;
* `N` denotes the number of firms;
* `tᵢ` denotes the number of usable pre-default observations for firm `i`.

## 1. General Requirements

### Field Format

* All sections and fields are required, including those of disabled measure families.
* Field names are case-sensitive.
* Missing, unknown or duplicate fields are invalid; no implicit defaults apply.
* All fields must satisfy their types, domains and configuration dependencies.

### Data Format

* Type coercion is not allowed.
* Values equal to `null` are invalid.
* Paths may be absolute or relative to the project root.
* Strings must be non-empty and trimmed; string comparisons are case-sensitive, except where filesystem rules apply.
* Booleans must be `true` or `false`.
* Both `integer` and `decimal` values must be finite JSON numbers; `integer` values must have no fractional part.
* Rates, proportions and quantiles are expressed in decimals; windows, lags and steps are integers, unless stated otherwise.

Dataset-independent constraints apply to all configuration fields.\
Dataset-dependent constraints and data requirements apply only to enabled measure families and active calculations.

## 2. Sections

| Name         | Type     | Description                       |
| ------------ | -------- | --------------------------------- |
| `dataset`    | `string` | Path to the MAT dataset.          |
| `execution`  | `object` | Execution settings.               |
| `analysis`   | `object` | Analysis settings.                |
| `output`     | `object` | Output settings.                  |
| `measures`   | `object` | Settings for each measure family. |
| `comparison` | `object` | Comparative analysis settings.    |

The `dataset` field must identify an existing MAT file complying with [Dataset.md](Dataset.md).

## 3. Execution

| Name               | Type                  | Domain                                  | Description                                         |
| ------------------ | --------------------- | --------------------------------------- | --------------------------------------------------- |
| `mode`             | `string`              | Either `parallel` or `serial`.          | Execution mode.                                     |
| `parallel_profile` | `string`              | MATLAB parallel profile name or `auto`. | Parallel profile; `auto` uses the MATLAB default.   |
| `workers`          | `integer` or `string` | Positive integer or `auto`.             | Number of workers; `auto` uses the profile setting. |
| `random_seed`      | `integer`             | Value in range `[0, 4294967295]`.       | Random seed for reproducibility.                    |
| `show_progress`    | `boolean`             | Either `true` or `false`.               | Display execution progress.                         |

The fields `parallel_profile` and `workers` apply only in parallel mode.

## 4. Analysis

| Name               | Type      | Domain                                | Description                                                                        |
| ------------------ | --------- | ------------------------------------- | ---------------------------------------------------------------------------------- |
| `dataset`          | `boolean` | Either `true` or `false`.             | Analyze the input dataset.                                                         |
| `result_serial`    | `string`  | Execution identifier or `latest`.     | Saved execution identifier; `latest` selects the latest result per measure family. |
| `smoothing_window` | `integer` | Integer greater than or equal to `1`. | Smoothing window applied to plots.                                                 |

* The `smoothing_window` value must not exceed the length of the plotted series.
* Analysis of previously saved results requires the corresponding MAT files.
* Comparative analysis of saved results requires all participating results to share the same execution identifier and satisfy the requirements specified in [Section 7](#7-comparative-analysis).

## 5. Output

| Name                 | Type      | Domain                    | Description                            |
| -------------------- | --------- | ------------------------- | -------------------------------------- |
| `result_directory`   | `string`  | Non-empty string.         | Result directory.                      |
| `result_prefix`      | `string`  | Non-empty string.         | Result filename prefix.                |
| `save_mat`           | `boolean` | Either `true` or `false`. | Save results as MAT files.             |
| `save_excel`         | `boolean` | Either `true` or `false`. | Save results as Excel files.           |
| `template_directory` | `string`  | Non-empty string.         | Report template directory.             |
| `template_prefix`    | `string`  | Non-empty string.         | Report template filename prefix.       |
| `overwrite`          | `boolean` | Either `true` or `false`. | Allow existing outputs to be replaced. |

* At least one output format or applicable analysis must be enabled.
* Prefixes must be valid filename components without path separators.
* The `result_directory` must be writable if `save_mat` or `save_excel` is `true`.
* Excel output requires matching readable templates.

## 6. Measures

A configuration must be supplied for each measure family.\
Each configuration requires the following common fields in addition to the family-specific fields:

| Name      | Type      | Domain                    | Description                                         |
| --------- | --------- | ------------------------- | --------------------------------------------------- |
| `enabled` | `boolean` | Either `true` or `false`. | Execute the measure family.                         |
| `analyze` | `boolean` | Either `true` or `false`. | Analyze the measure family results.                 |
| `compare` | `boolean` | Either `true` or `false`. | Include the measure family in comparative analysis. |

* At least one measure family must be enabled for computation.
* If `analyze` or `compare` is `true`, `enabled` must be `true`.
* If `compare` is `true`, `comparison.enabled` must be `true`.

Family-specific dataset requirements and computational constraints are documented separately.

### 6.1. Bubbles Detection (`bubbles_detection`)

| Name                  | Type                  | Domain                                          | Description                                                 |
| --------------------- | --------------------- | ----------------------------------------------- | ----------------------------------------------------------- |
| `cv_method`           | `string`              | Either `finite_sample` or `wild_bootstrap`.     | Critical-value estimation method.                           |
| `cv_quantile`         | `decimal`             | Value in range `[0.90, 0.99]`.                  | Critical-value quantile.                                    |
| `max_lag`             | `integer`             | Value in range `[0, 10]`.                       | Maximum lag order.                                          |
| `lag_selection`       | `string`              | One of `aic`, `bic`, `fixed`, `fpe` or `hqic`.  | Lag selection criterion.                                    |
| `min_bubble_duration` | `integer` or `string` | Value in range `[3, ceil(0.2 × tᵢ)]` or `auto`. | Minimum bubble duration; `auto` selects it from the sample. |

### 6.2. Component (`component`)

| Name                      | Type      | Domain                         | Description                                                  |
| ------------------------- | --------- | ------------------------------ | ------------------------------------------------------------ |
| `window_length`           | `integer` | Value in range `[21, 252]`.    | Rolling window length.                                       |
| `catfin_confidence_level` | `decimal` | Value in range `[0.90, 0.99]`. | `CATFIN` confidence level.                                   |
| `catfin_decay_factor`     | `decimal` | Value in range `[0.50, 0.99]`. | `CATFIN` exponential decay factor.                           |
| `catfin_gpd_threshold`    | `decimal` | Value in range `[0.01, 0.10]`. | `CATFIN` GPD threshold parameter.                            |
| `absorption_fraction`     | `decimal` | Value in range `[0.2, 0.8]`.   | `Absorption Ratio` component fraction.                       |
| `surprise_quantile`       | `decimal` | Value in range `(0.5, 1)`.     | `Correlation Surprise` and `Turbulence Index` plot quantile. |

### 6.3. Connectedness (`connectedness`)

| Name                   | Type      | Domain                         | Description                             |
| ---------------------- | --------- | ------------------------------ | --------------------------------------- |
| `window_length`        | `integer` | Value in range `[21, 252]`.    | Rolling window length.                  |
| `granger_significance` | `decimal` | Value in range `(0.00, 0.10]`. | Granger-causality significance level.   |
| `robust_p_values`      | `boolean` | Either `true` or `false`.      | Use HAC-robust p-values.                |
| `dci_threshold`        | `decimal` | Value in range `(0.00, 0.20]`. | Degree of connectedness plot threshold. |

### 6.4. Cross-Entropy (`cross_entropy`)

| Name                    | Type      | Domain                           | Description                    |
| ----------------------- | --------- | -------------------------------- | ------------------------------ |
| `window_length`         | `integer` | Value in range `[21, 252]`.      | Rolling window length.         |
| `entity_type`           | `string`  | Either `firms` or `groups`.      | Entity aggregation level.      |
| `recovery_rate`         | `decimal` | Value in range `(0, 1]`.         | Recovery rate.                 |
| `probability_weighting` | `string`  | Either `equal` or `exponential`. | Default-probability weighting. |
| `distribution`          | `string`  | Either `normal` or `student_t`.  | CIMDO reference distribution.  |

### 6.5. Cross-Quantilogram (`cross_quantilogram`)

| Name                     | Type      | Domain                                                                   | Description                                    |
| ------------------------ | --------- | ------------------------------------------------------------------------ | ---------------------------------------------- |
| `quantile`               | `decimal` | Value in range `[0.01, 0.10]`.                                           | Lower-tail quantile.                           |
| `max_lag`                | `integer` | Value in range `[10, 60]`.                                               | Maximum lag order.                             |
| `confidence_method`      | `string`  | Either `stationary_bootstrap` or `self_normalization`.                   | Confidence-bound method.                       |
| `significance_level_sb`  | `decimal` | Value in range `(0, 0.10]`.                                              | Stationary bootstrap significance level.       |
| `bootstrap_iterations`   | `integer` | Value in range `[10, 1000]`.                                             | Stationary bootstrap replications.             |
| `significance_level_sn`  | `decimal` | One of `0.005`, `0.01`, `0.025`, `0.05` or `0.10`.                       | Self-normalization significance level.         |
| `min_subsample_fraction` | `decimal` | One of `0.00`, `0.01`, `0.03`, `0.05`, `0.10`, `0.15`, `0.20` or `0.30`. | Self-normalization minimum subsample fraction. |

The fields `significance_level_sb` and `bootstrap_iterations` apply only when `confidence_method` is `stationary_bootstrap`.\
The fields `significance_level_sn` and `min_subsample_fraction` apply only when `confidence_method` is `self_normalization`.

The `compare` field must be `false`.

### 6.6. Cross-Sectional (`cross_sectional`)

| Name                         | Type      | Domain                         | Description                                                       |
| ---------------------------- | --------- | ------------------------------ | ----------------------------------------------------------------- |
| `confidence_level`           | `decimal` | Value in range `[0.90, 0.99]`. | Tail-risk confidence level.                                       |
| `market_decline`             | `decimal` | Value in range `[0.1, 0.6]`.   | Market decline magnitude for LRMES.                               |
| `capital_adequacy_ratio`     | `decimal` | Value in range `[0.03, 0.20]`. | Capital adequacy ratio.                                           |
| `separate_accounts_fraction` | `decimal` | Value in range `[0.0, 1.0]`.   | Fraction of separate accounts retained in liabilities.            |
| `liability_roll_months`      | `integer` | Value in range `[0, 6]`.       | Liability roll interval in calendar months; `0` disables rolling. |

### 6.7. Default (`default`)

| Name                            | Type                 | Domain                                            | Description                                                      |
| ------------------------------- | -------------------- | ------------------------------------------------- | ---------------------------------------------------------------- |
| `window_length`                 | `integer`            | Value in range `[21, 252]`.                       | Rolling window length.                                           |
| `option_pricing_model`          | `string`             | Either `black_scholes_merton` or `gram_charlier`. | Structural option pricing model.                                 |
| `long_short_liabilities_ratio`  | `decimal` or `array` | Positive number or array of `N` positive numbers. | Long-term to short-term liabilities ratio.                       |
| `capital_adequacy_ratio`        | `decimal`            | Value in range `[0.03, 0.20]`.                    | Capital adequacy ratio.                                          |
| `systematic_factors`            | `integer`            | Value in range `[2, N]`.                          | Number of `Distress Insurance Premium` systematic factors.       |
| `loss_given_default`            | `decimal`            | Value in range `(0.0, 1.0]`.                      | `Distress Insurance Premium` loss given default.                 |
| `importance_sampling_threshold` | `decimal`            | Value in range `[0.05, 0.20]`.                    | `Distress Insurance Premium` importance-sampling loss threshold. |
| `simulation_samples`            | `integer`            | Value in range `[50, 1000]`.                      | `Distress Insurance Premium` simulation sample count.            |
| `simulation_iterations`         | `integer`            | Value in range `[5, 100]`.                        | `Distress Insurance Premium` simulation iteration count.         |
| `scca_confidence_level`         | `decimal`            | Value in range `[0.90, 0.99]`.                    | `Systemic Contingent Claims Analysis` confidence level.          |

* If `long_short_liabilities_ratio` is an array, its elements must follow the order of `FirmNames`.

### 6.8. Liquidity (`liquidity`)

| Name                               | Type      | Domain                                                           | Description                                         |
| ---------------------------------- | --------- | ---------------------------------------------------------------- | --------------------------------------------------- |
| `long_window_length`               | `integer` | Value in range `[90, 252]`.                                      | Long window length.                                 |
| `medium_window_length`             | `integer` | Value in range `[21, 89]`.                                       | Medium window length.                               |
| `short_window_length`              | `integer` | Value in range `[5, 20]`.                                        | Short window length.                                |
| `mem_type`                         | `string`  | One of `baseline`, `asymmetric`, `asymmetric_power` or `spline`. | `Illiquidity Measure` multiplicative error model.   |
| `roll_sweeps`                      | `integer` | Integer greater than or equal to `500`.                          | `Roll Implicit Spread` Gibbs sampler sweeps.        |
| `roll_initial_coefficient`         | `decimal` | Value in range `(0.0, ∞)`.                                       | `Roll Implicit Spread` initial coefficient.         |
| `roll_initial_innovation_variance` | `decimal` | Value in range `(0.0, ∞)`.                                       | `Roll Implicit Spread` initial innovation variance. |

* The `long_window_length` value must be at least twice `medium_window_length`, and `medium_window_length` must be at least twice `short_window_length`.

### 6.9. Regime Switching (`regime_switching`)

| Name           | Type      | Domain                    | Description                |
| -------------- | --------- | ------------------------- | -------------------------- |
| `two_states`   | `boolean` | Either `true` or `false`. | Fit the two-state model.   |
| `three_states` | `boolean` | Either `true` or `false`. | Fit the three-state model. |
| `four_states`  | `boolean` | Either `true` or `false`. | Fit the four-state model.  |

At least one of `two_states`, `three_states` or `four_states` must be `true` when `enabled` is `true`.

### 6.10. Spillover (`spillover`)

| Name               | Type      | Domain                                | Description                                 |
| ------------------ | --------- | ------------------------------------- | ------------------------------------------- |
| `window_length`    | `integer` | Value in range `[21, 252]`.           | Rolling window length.                      |
| `window_step`      | `integer` | Value in range `[1, 10]`.             | Spacing between estimation windows.         |
| `fevd_type`        | `string`  | Either `generalized` or `orthogonal`. | Forecast error variance decomposition type. |
| `var_lags`         | `integer` | Value in range `[1, 3]`.              | VAR lag order.                              |
| `forecast_horizon` | `integer` | Value in range `[1, 10]`.             | Forecast horizon.                           |

### 6.11. Tail Dependence (`tail_dependence`)

| Name                     | Type      | Domain                         | Description                                      |
| ------------------------ | --------- | ------------------------------ | ------------------------------------------------ |
| `window_length`          | `integer` | Value in range `[21, 252]`.    | Rolling window length.                           |
| `tail_fraction`          | `decimal` | Value in range `[0.05, 0.20]`. | Lower-tail fraction.                             |
| `initial_sample_penalty` | `decimal` | Value in range `[0.0, 1.0)`.   | Initial tail-dependence penalty multiplier.      |
| `frm_quantile`           | `decimal` | Value in range `[0.01, 0.10]`. | `Financial Risk Meter` quantile.                 |
| `frm_max_steps`          | `integer` | Value in range `[50, 1000]`.   | Maximum `Financial Risk Meter` regression steps. |

## 7. Comparative Analysis

| Name                      | Type      | Domain                                   | Description                                      |
| ------------------------- | --------- | ---------------------------------------- | ------------------------------------------------ |
| `enabled`                 | `boolean` | Either `true` or `false`.                | Execute the comparative analysis.                |
| `analyze`                 | `boolean` | Either `true` or `false`.                | Analyze comparative analysis results.            |
| `cutoff`                  | `integer` | Value in range `[1, T - 99]`.            | First retained observation (one-based).          |
| `granger_weight`          | `decimal` | Value in range `[0.0, ∞)`.               | Granger-causality score weight.                  |
| `logistic_weight`         | `decimal` | Value in range `[0.0, ∞)`.               | Logistic regression score weight.                |
| `predictive_power_weight` | `decimal` | Value in range `[0.0, ∞)`.               | Predictive Power Score weight.                   |
| `price_discovery_weight`  | `decimal` | Value in range `[0.0, ∞)`.               | Price discovery score weight.                    |
| `max_lag`                 | `integer` | Integer greater than or equal to `1`.    | Maximum lag order.                               |
| `lag_selection`           | `string`  | One of `aic`, `bic`, `fpe` or `hqic`.    | Lag selection criterion.                         |
| `granger_significance`    | `decimal` | Value in range `[0.01, 0.10]`.           | Granger-causality significance level.            |
| `adjusted_mcfadden_r2`    | `boolean` | Either `true` or `false`.                | Use adjusted McFadden pseudo-R².                 |
| `predictive_power_folds`  | `integer` | Value in range `[2, 10]`.                | `Predictive Power Score` cross-validation folds. |
| `price_discovery_metric`  | `string`  | Either `gonzalo_granger` or `hasbrouck`. | Price discovery metric.                          |

* If `analyze` is `true`, `enabled` must be `true`.
* If `enabled` is `true`, at least one measure family must have `compare` set to `true`.
* At least one score weight must be positive; `0` disables that scoring method.
* Measure families participating in comparative analysis must use identical values for semantically equivalent configuration parameters.
