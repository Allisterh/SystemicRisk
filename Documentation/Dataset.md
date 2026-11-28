# Dataset Specification

**Status:** Proposed schema, version 1 — for review; not yet implemented.  
**Compatibility target:** MATLAB R2023b or later.  
**Audit baseline:** [SystemicRisk master, 9a9654c](https://github.com/TommasoBelluzzo/SystemicRisk/commit/9a9654c954fc30ef94bc6451095a4e86b899ace2).  
**Scope:** Operational framework input only; not the public API of `Core/` and not the result-file format.

## 1. Purpose

The operational framework consumes a MAT file that contains an already prepared financial dataset. The source of the observations is outside the framework's responsibility. Excel workbooks, CSV files, JSON documents, databases and other sources may be converted by independent processes. SystemicRisk may provide `parse_excel` as a standalone convenience function. The framework must not automatically parse source files, refresh caches, fetch observations, impute data, infer distress events or overwrite the input MAT file.

The JSON configuration identifies the dataset path and execution parameters. The dataset contains financial observations and the information required to interpret them, not the execution settings. `Documentation/Configuration.md` will specify the configuration separately.

The schema below is proposed as a minimal, explicit, source-independent replacement for the legacy `ds` structure. Existing files are not yet compliant; a separately invoked migration is necessary. Schema version 1 is a proposed data-contract version, independent of the SystemicRisk release version.

## 2. MAT file contract

- The file has a `.mat` extension and contains exactly one top-level variable named `dataset`, a scalar MATLAB structure. Use `save(file,"dataset")` from MATLAB. Native MAT encodings supported by R2023b may be used; both standard and v7.3 file variants must be tested before advertising support for both.
- Field names are case-sensitive `PascalCase` and must match this document. JSON keys use the separate `snake_case` convention.
- Required fields must be present. An unavailable optional field is omitted; an empty array, empty string or all-NaN matrix is not an alternative representation of an absent field. A supplied optional field is validated even if the current configuration does not use it.
- Reject unknown schema versions, unexpected fields, wrong types and dimensions. Reject embedded executable objects such as function handles, custom classes and unrelated variables. The loader must not silently convert types, transpose data, sort dates, modify observations or synthesize fields.
- Input files must come from trusted sources. Structural validation is not a sandbox for loading hostile MAT files. Reject nonconforming metadata where possible before loading and validate the loaded content before dispatch. No executable expressions belong in the configuration or dataset.

### 2.1. Dimensions and common types

| Symbol | Definition |
| --- | --- |
| `T` | Number of observation dates (`numel(dataset.Dates)`). |
| `N` | Number of firms (`numel(dataset.FirmNames)`). |
| `K` | Number of state variables, if present. |
| `G` | Number of groups, if present. |
| `C` | Number of crisis events or ranges, if present. |

All financial arrays are full, real MATLAB `double` matrices, not sparse, complex, integer or logical arrays. Date vectors are MATLAB `datetime` arrays with no time zone, midnight values and the exact specified orientation. Text is a MATLAB `string` array, not a character vector or cell array. Identifiers are nonmissing, nonempty, trimmed strings. Dates and columns must be aligned by the data producer. Column `j` refers to `FirmNames(j)` in every firm-specific array; row `i` refers to `Dates(i)` in every observation array. There is no implicit sorting, joining or reordering.

The structural contract permits nonempty datasets. The existing framework's minimum of three firms and 252 daily return observations remains an execution prerequisite during the framework migration, not a universal mathematical minimum. Some families and settings require more observations or valid firms; validate them before execution. Revisiting those minima belongs to the appropriate family review.

## 3. Required fields

| Field | MATLAB type and dimensions | Meaning and validation |
| --- | --- | --- |
| `SchemaVersion` | `double`, scalar | Integer equal to `1`. Independent of the software version. |
| `Dates` | `datetime`, T-by-1 | Daily financial observation dates, strictly increasing, unique, nonmissing (`NaT` forbidden), midnight and unzoned. Non-trading days need not be inserted. All dates refer to the same observation calendar. |
| `FirmNames` | `string`, 1-by-N | Stable, unique firm identifiers in column order. No missing or empty entries, leading/trailing whitespace or case-insensitive duplicates. These are identifiers, not necessarily legal company names. Legacy Excel-export naming restrictions are handled by the reporting adapter, not imposed on the source schema. |
| `Returns` | `double`, T-by-N | Daily natural logarithmic returns, expressed as decimals, not percentages. Negative and zero returns are valid. NaN denotes missing observations; infinity is invalid. No implicit conversion from prices or simple returns. |
| `DefaultDates` | `datetime`, 1-by-N | Effective first excluded observation per firm for the legacy default/delisting exclusion policy; `NaT` means no known exclusion within the sample. These are supplied operational event dates, not a claim that a legal default has been established. See Section 7. |

## 4. Optional observation fields

Fields may be omitted unless required by the selected execution. Presence alone does not imply sufficient usable data.

| Field | MATLAB type and dimensions | Financial meaning and validation |
| --- | --- | --- |
| `IndexName` | `string`, scalar | Identifier of the benchmark. Required together with `IndexReturns`; neither may appear alone. |
| `IndexReturns` | `double`, T-by-1 | Daily benchmark natural logarithmic returns in decimal units, finite throughout. Replaces legacy `Index`, which contains returns rather than index levels. |
| `Prices` | `double`, T-by-N | Observed/appropriately adjusted share prices in currency units per share. Finite observed prices strictly positive; NaN permitted where genuinely missing. No zero placeholders. Adjustment convention must be documented by the producer; no automated price/return reconciliation in the framework. |
| `Volumes` | `double`, T-by-N | Daily monetary trading volume (traded value), not a share count. Nonnegative observed values, NaN allowed. Uses the same currency and base monetary unit as `Capitalizations`. Zero is a genuine zero-trading-value observation, not a missing-data marker. |
| `Capitalizations` | `double`, T-by-N | Market capitalizations, in base currency units. Nonnegative observed values, NaN allowed. Runners dividing by capitalization require strictly positive denominators in their usable sample. |
| `RiskFreeRate` | `double`, T-by-1 | Annualized risk-free interest rate in decimals (e.g., 0.03 represents 3% per annum), finite; negative rates allowed. Daily observations of an annualized rate, not a daily return. Compounding convention must be consistent with the selected model; source/tenor conventions require confirmation in the scientific review. |
| `CDS` | `double`, T-by-N | Credit default swap spreads, annualized decimal spread, not basis points (100 basis points = 0.01). Nonnegative observed values, NaN allowed. Producer documents contract tenor and comparable quote conventions. |
| `Liabilities` | `double`, T-by-N | Book liabilities aligned to observation dates, in base currency units; nonnegative observed values, NaN allowed. This is the direct input required by the Cross-Sectional and Default families. Producer may derive it from assets less equity. |
| `Assets` | `double`, T-by-N | Book assets, in base currency units; nonnegative observed values, NaN allowed. Retained for descriptive analysis and source completeness, not needed as a mandatory substitute for liabilities. |
| `Equity` | `double`, T-by-N | Book equity, in base currency units; signed observed values, NaN allowed. Retained for descriptive analysis; not used to infer insolvencies automatically. |
| `SeparateAccounts` | `double`, T-by-N | Separate account balances, in base currency units; nonnegative observed values, NaN allowed. Optional adjustment to Cross-Sectional liabilities; genuine non-applicability can be represented by zero. |
| `StateVariables` | `double`, T-by-K | Aligned explanatory financial/economic variables; K >= 1; finite throughout during the legacy-framework phase. Units depend on the variable; no generic normalization or interpolation. |
| `StateVariableNames` | `string`, 1-by-K | Unique nonmissing identifiers in state-variable column order. Required with `StateVariables`; neither may appear alone. |
| `InsolvencyDates` | `datetime`, 1-by-N | First excluded observation for the insolvency-sensitive legacy Default workflow; `NaT` means no known event within the sample. Required when Default is enabled. See Section 7. |
| `Currency` | `string`, scalar | Common currency for monetary observations; required if any of `Prices`, `Volumes`, `Capitalizations`, `Liabilities`, `Assets`, `Equity`, `SeparateAccounts` is supplied. Proposed uppercase ISO 4217 code; currency-code validity check and supported code list to be established in implementation. |
| `BalanceSheetAlignment` | `string`, scalar | Required if any book-balance field is supplied. Exactly `"point_in_time"` or `"retrospective"`. See Section 6. |
| `BalanceSheetAvailability` | scalar `struct` | Required for `"point_in_time"` book balances; omitted for `"retrospective"`. Contains only the matching per-field T-by-N datetime matrices described in Section 6. |

Amounts in `Volumes`, `Capitalizations`, `Assets`, `Equity`, `Liabilities` and `SeparateAccounts` are expressed in the same base currency unit, not mixed units such as currency versus millions of currency. Exchange rates and unit conversions belong to external data preparation. This common-unit policy is a proposed breaking change relative to potentially mixed legacy inputs. Verify the actual source scale before migrating; the framework cannot infer it from magnitudes. A value in base units may be large, so numerical scaling inside an individual model remains a model-specific matter. Negative rates and equity are intentionally permitted; blanket nonnegative validation is inappropriate.

`Assets` and `Equity` do not have to accompany `Liabilities`. When all three are supplied and describe the same accounting basis and dates, they must be consistent with assets = liabilities + equity wherever all three are known. A numerical tolerance and treatment of distinct accounting bases must be agreed before implementing this check. No silent replacement of liabilities is allowed. When `SeparateAccounts` is supplied, ensure the configured adjustment does not make target liabilities invalid; the exact constraint depends on the Cross-Sectional parameters.

## 5. Optional classification and crisis information

### 5.1. Groups

Omit `Groups` for an ungrouped dataset. Otherwise supply a scalar structure with exactly these fields:

| Field | Type and dimensions | Meaning |
| --- | --- | --- |
| `Names` | `string`, G-by-1 | Unique nonempty group names. |
| `ShortNames` | `string`, G-by-1 | Unique nonempty group labels for reporting. |
| `Membership` | `double`, 1-by-N | Integer indices in 1 through G, assigning each firm to exactly one group. All groups must have at least one member. |

This explicit membership removes the legacy requirement that group membership is encoded solely by contiguous column boundaries. Group order is the order in `Names`. Until the runners support arbitrary memberships directly, the adapter must validate or explicitly construct a consistent group-specific ordering and preserve the mapping back to original firm order; it must not reorder the canonical dataset. A single group is structurally valid, but group-mode Cross-Entropy needs at least two usable groups and any additional constraints established by its existing kernel. Connectedness without groups omits group-specific measures. Group definitions are static over the supplied sample; dynamic memberships are outside the initial schema.

### 5.2. Crises

Omit `Crises` when no crisis annotations are provided. Otherwise supply a scalar structure with exactly these fields:

| Field | Type and dimensions | Meaning |
| --- | --- | --- |
| `Type` | `string`, scalar | `"events"` or `"ranges"`. Preserve the distinction because the existing Comparison analysis treats them differently. |
| `Names` | `string`, C-by-1 | Unique nonempty crisis identifiers/labels. |
| `StartDates` | `datetime`, C-by-1 | Event dates or inclusive range starts. |
| `EndDates` | `datetime`, C-by-1 | Equal to `StartDates` for events; inclusive range ends for ranges. |

C >= 1, dates valid and not `NaT`, start <= end. Event dates must coincide with actual dataset observations. Ranges may start/end between observations, must overlap the dataset and contain at least one observed date. Overlapping ranges are allowed; the overall crisis indicator is the union, not a sum. Do not silently clip or shift boundaries. The framework derives overall and individual crisis masks from dates. The legacy Comparison runner requires crisis annotations for its full existing workflow, at least two selected output indicators, and adequate valid observations after the comparison cutoff. It currently enforces at least 100 observations after the cutoff. Annotations outside the comparison sample do not establish usable crisis observations. A future separation of comparisons that do not require crises is a separate design decision.

## 6. Temporal alignment and data availability

Dates define an ordered trading-observation grid. A return at date i represents the interval from the previous observation to that date; the producer is responsible for the initial return and for consistent calendar, trading session and corporate-action treatment. Do not assume that one calendar day equals one trading observation. All optional financial observations must already be aligned to this grid. There is no runtime resampling, interpolation, forward filling or automatic gap repair.

A period-end balance is not necessarily observable at that period end. For each supplied book-balance field (`Assets`, `Equity`, `Liabilities`, `SeparateAccounts`), the proposed `BalanceSheetAlignment` policy is:

- `"point_in_time"`: `BalanceSheetAvailability` contains one datetime T-by-N matrix with the identical field name for each supplied book-balance series. Each nonmissing value has a nonmissing date on or before its observation date, representing when that specific information became available. Missing values have `NaT` availability. Repeated balance observations may repeat their availability date. For a derived liability, availability must account for all source values. This validates timing consistency, not the truth of an externally supplied date or the absence of subsequent revisions.
- `"retrospective"`: the producer cannot establish point-in-time availability or explicitly prepared ex-post observations. Such data may support historical analysis but must not be represented as point-in-time monitoring evidence. An execution requiring point-in-time input must reject it. The matching configuration option and failure policy belong in `Configuration.md`.

The legacy parser copies a reporting quarter's values to every observation within that quarter and has no publication dates. Do not fabricate them when migrating historical examples; retain the retrospective classification unless actual availability evidence can be obtained. The legacy Cross-Sectional `forward_roll_data` transformation additionally samples/repeats values according to a configured month count. Preserve that behavior explicitly during migration until the family review determines whether it is still scientifically appropriate. State variables and market data likewise must be prepared without look-ahead when point-in-time monitoring is claimed; the initial schema does not prove their historical vintage or time-of-day availability. Distress labels inferred retrospectively and full-sample calculations can also invalidate real-time interpretation even when balance dates pass.

## 7. Missing values and distress events

- `NaN` is the only missing observation representation for firm-specific numeric arrays. Never use infinity, zero or an invented value to represent missing data. Rates and state variables are required finite when supplied under the legacy execution contract; a broader missing-data policy can be considered during family reviews.
- `NaT` in `DefaultDates` or `InsolvencyDates` explicitly means no known exclusion within the sample; it does not prove that a firm never defaulted or became insolvent. A nonmissing date must match a row of `Dates` and be an effective observation date, not an off-grid legal-event timestamp. Do not infer a date from missing values.
- During migration, the producer prepares the same default exclusion convention already used by the legacy parser: all supplied firm-specific numeric series are NaN from the effective default date onward. Before default, usable data remain as supplied. This policy deliberately keeps the legacy calculation inputs reproducible; it does not require deletion of a producer's original raw records. No automatic insolvency mask is applied to all fields; the insolvency-sensitive Default runner uses the supplied date for its own explicitly scoped calculations.
- An omitted insolvency field is unknown/not supplied, distinct from an all-NaT field. A first-row exclusion or an entirely missing required series does not satisfy legacy per-firm computation prerequisites. Reject those cases when applicable rather than guessing a sample.
- Structural validation permits pre-listing and internal gaps represented as NaN. That does not mean the current kernels accept them. During the legacy-framework phase, execution validation must enforce the actual sample requirements of each runner (including contiguous finite pre-default prefixes where it slices and passes an entire series, and sufficient complete cross-sections in rolling windows). Do not automatically discard columns or fill gaps at the loader. Existing kernel-specific missing-value handling must be audited and retained or corrected explicitly. No general unbalanced-panel support is certified by this schema.
- Dates of exclusion are supplied by the producer, not detected from terminal zero runs or negative equity by the operational framework. Legacy inferred dates can be migrated as historical exclusion markers only, with provenance/limitations documented; they are not verified default/insolvency events and may use future information. For real-time monitoring, the producer must establish when an exclusion became knowable. Schema version 1 does not certify point-in-time event provenance automatically.

## 8. Execution requirements by measure family

The table identifies inputs beyond the required common fields, based on the current full family runners. It is a preflight contract for legacy integration, not a promise that each individual metric requires the entire row or that arbitrary well-shaped inputs guarantee a successful fit. Optional fields that activate a code path must satisfy that path's constraints. Parameter-dependent conditions belong in `validate_execution` and `Configuration.md`.

| Family | Additional required fields | Optional / conditional |
| --- | --- | --- |
| Bubbles Detection | `Prices`, `Capitalizations` | Exclusion dates; sufficient pre-default price history for configured PSY lag/bootstrap settings. Capitalizations are needed for BC and BCP, notwithstanding the old README. |
| Component | None | Complete-window coverage for covariance/PCA and CATFIN; current runner indexes three PCA components and its CATFIN tail-fitting windows must be long enough. |
| Connectedness | None | `Groups` for between-group measures and labels; sufficient observations and usable firms for causal network estimation. |
| Cross-Entropy | `CDS` | `Groups` mandatory for group selection; `Capitalizations`, `Liabilities` add ranking portfolios on the large-cross-section branch. Adequate active distinct portfolio members and valid CDS-derived probabilities for configured recovery parameter. Group selection and ranking logic must be audited before claiming large-group support. |
| Cross-Quantilogram | `IndexName`, `IndexReturns` | `StateVariables` + names for partial cross-quantilograms; valid pre-default samples and lag/inference settings. |
| Cross-Sectional | `IndexName`, `IndexReturns`, `Capitalizations`, `Liabilities` | `SeparateAccounts` (adjustment), `StateVariables` + names (conditioning variables); sufficient per-firm history and valid liabilities. |
| Default | `Capitalizations`, `CDS`, `Liabilities`, `RiskFreeRate`, `InsolvencyDates` | Default and insolvency masks; valid sample lengths, positive inputs where required by existing structural models, enough firms for joint-risk calculations. |
| Liquidity | `Prices`, `Volumes`, `Capitalizations` | `StateVariables` + names activate conditional illiquidity; valid denominators and adequate per-firm windows. |
| Regime Switching | None | Sufficient pre-default return history for selected state models. |
| Spillover | None | Sufficient active series and observations for VAR/FEVD settings and step size; mask outputs from default. |
| Tail Dependence | None | `StateVariables` + names for FRM conditioning; sufficient observations and usable peers for regressions. |
| Comparison | `Crises` for full legacy workflow | At least two compatible selected indicators aligned to `Dates`, cutoff and sufficient observations, crisis variation when demanded by the comparison analysis. Consumes results, not only the input dataset. |

All families have shared date, firm and return inputs under the proposed schema even where a particular mathematical kernel does not consume returns. Family availability is determined from the actual fields, their contents and the configuration. Do not persist or trust `Supports*` flags. If an enabled family is incompatible, report an actionable validation error before any calculation begins; do not silently skip it. Runtime numerical failures may still occur after successful preflight and require the separate execution failure contract.

## 9. Example: minimal canonical dataset construction

The following is an illustrative schema-construction example, not a runnable numerical test fixture. `dates`, `firm_names` and `returns` are already prepared and aligned by the caller. The caller has established that no exclusion occurred within this sample.

```matlab
n = numel(firm_names);

dataset = struct();
dataset.SchemaVersion = 1;
dataset.Dates = dates;
dataset.FirmNames = firm_names;
dataset.Returns = returns;
dataset.DefaultDates = NaT(1,n);

save("Datasets/PreparedDataset.mat","dataset");
```

For Cross-Quantilogram, for example, additionally provide `IndexName` and `IndexReturns`. For Default, provide the required book and market inputs, their currency/alignment metadata and insolvency dates. None of these are JSON measure parameters.

## 10. Loading and validation

The intended script sequence is direct: `load_configuration`, `load_dataset`, `validate_execution`, `execute_measures`, `process_results`. No `run_systemicrisk` wrapper is needed. Proposed interfaces:

```matlab
dataset = load_dataset(configuration.Dataset.Path);

validate_dataset(dataset);
```

`load_dataset` validates before returning; a separate `validate_dataset` invocation is useful for dataset producers, not required twice in the normal script. A producer may call the standalone validator before saving. These functions are not implemented yet. Strict validation uses non-converting checks for class, shape, values and cross-field constraints. Report stable `SystemicRisk:*` error identifiers, precise field names and the expected contract. The execution validation stage additionally checks configuration, measure requirements, sample adequacy and runtime availability. No legacy compatibility conversion is performed implicitly by `load_dataset`.

The following are minimum implementation tests: valid minimal dataset; valid full dataset; incorrect top-level variable; wrong schema version; unexpected field; wrong types/orientations; repeated/unsorted dates; repeated identifiers; missing or invalid required fields; mismatched shapes; Inf/complex/sparse observations; valid negative rates/equity and zero returns/volumes; missing optional field versus empty/all-missing field; partial benchmark/state-variable pairs; invalid groups and crises; invalid/off-grid event dates and nonmissing post-default observations; retrospective alignment rejection in point-in-time mode; future availability dates; enabled-family input requirements; parameter-dependent sample eligibility; all four migrated example datasets; and a Component `run.m` smoke test. Test R2023b explicitly; no execution evidence exists for this proposed schema yet.

## 11. Migration and scope boundaries

The distributed MAT files use the legacy variable `ds` and `Version = 'v3.7'`. An explicit one-time migration or a standalone `parse_excel` call must produce a new file; preserve the old example files until migration and operational regression are accepted. Map fields according to the companion audit, and do not merely rename the top-level variable. In particular, verify currency and scale, alignment and event provenance before producing a schema-compliant dataset. The current four fixtures contain no publication-date metadata; do not invent it. Where sources lack facts, retain legacy fixtures separately and use documented synthetic fixtures for new-contract tests until migration can be completed correctly.

Keep the runtime dataset immutable. Compute derived counts, labels, masks, capabilities and compatibility representations inside the framework as needed; move output metadata and executable analysis dispatch out of the input dataset. A temporary explicit canonical-to-legacy adapter may allow existing runners and their 37 core source files to remain unchanged during the framework phase. The adapter must reproduce known existing behavior, not obscure intentional financial changes. Remove it when all relevant runner interfaces have been migrated.

## 12. Decisions to approve before implementation

The agreed architecture is MAT-only input, external source preparation, strict validation and separate documentation. The exact schema in this document is proposed. Review these decisions in particular:

1. Top-level `dataset` variable, flat native structure, strict field names and missing optional fields represented by omission; native `datetime`/`string` types.
2. Required firm returns and default exclusion dates, optional benchmark pair, and legacy sample minima enforced at execution rather than universally in the structural schema.
3. Common base monetary unit and currency; no automatic scaling; liability consistency tolerance and market-price adjustment convention. Confirm actual legacy units/currency and quote conventions before migration.
4. Explicit group membership, crisis structure and effective observation dates rather than offsets. Retain pre-masked default convention for the legacy phase and leave legal-event classification to the producer.
5. Point-in-time availability metadata versus retrospective classification; confirm whether this degree of metadata is acceptable, and define the execution mode that enforces it. Historical data cannot be labeled point-in-time merely because they are shape-valid.
6. Conditional missing-data and minimum-sample constraints, including exact preflight predicates for each runner and parameter combination. These remain to be implemented and tested; they do not authorize changes to mathematical kernels.

No new metric, model, input-source integration or unrelated feature is proposed. This document is a design specification, not a claim of current support or mathematical validation.
