# Dataset

The dataset must be a MAT file containing a single variable named `dataset` (a scalar MATLAB structure). Its path is specified in the [configuration](Configuration.md).

## 1. General requirements

Throughout this document, `T` denotes the number of observations, `N` the number of firms and `K` the number of state variables.

### Data format

* Field names are case-sensitive. Unknown fields are invalid.
* Omit unavailable optional fields rather than supplying empty or entirely missing arrays.
* Numeric arrays must be full, real `double` arrays. Infinities are invalid.
* Firm-specific financial matrices may contain `NaN` for missing observations.
* Dates must be unzoned `datetime` values at midnight.
* Strings must be nonmissing, nonempty and trimmed.

### Financial data

* Observations must be daily; non-trading days may be omitted.
* Financial time series must be aligned to `Dates` (rows) and, where applicable, `FirmNames` (columns).
* Monetary values must use a common currency and base unit (e.g. USD, not millions of USD).

## 2. Fields

### Required

| Field | Type | Size | Description |
| --- | --- | --- | --- |
| `SchemaVersion` | `double` | Scalar | `1`. |
| `Dates` | `datetime` | T × 1 | Unique, strictly increasing observation dates; no `NaT`. |
| `FirmNames` | `string` | 1 × N | Unique firm identifiers (case-insensitive). |
| `Returns` | `double` | T × N | Natural logarithmic returns in decimals. |
| `DefaultDates` | `datetime` | 1 × N | First exclusion date of each defaulted firm. |

### Optional

| Field | Type | Size | Description |
| --- | --- | --- | --- |
| `IndexName` | `string` | Scalar | Benchmark identifier. |
| `IndexReturns` | `double` | T × 1 | Finite benchmark log returns in decimals. |
| `Prices` | `double` | T × N | Share prices in currency units per share; positive. |
| `Volumes` | `double` | T × N | Daily monetary traded value, not share count; nonnegative. |
| `Capitalizations` | `double` | T × N | Market value of equity; nonnegative. |
| `RiskFreeRate` | `double` | T × 1 | Finite annualized decimal interest rates; negative rates allowed. |
| `CDS` | `double` | T × N | Nonnegative CDS spreads in decimals (100 basis points = 0.01). |
| `Assets` | `double` | T × N | Book assets; nonnegative. |
| `Equity` | `double` | T × N | Book equity; negative values allowed. |
| `Liabilities` | `double` | T × N | Book liabilities; nonnegative. |
| `SeparateAccounts` | `double` | T × N | Separate account balances; nonnegative. |
| `StateVariables` | `double` | T × K | Finite explanatory variables; K ≥ 1. |
| `StateVariableNames` | `string` | 1 × K | Unique state-variable identifiers in column order. |
| `InsolvencyDates` | `datetime` | 1 × N | First insolvency exclusion date of each affected firm. |
| `Currency` | `string` | Scalar | Common currency; uppercase ISO 4217 code. |
| `Groups` | `struct` | Scalar | Firm classifications (see below). |
| `Crises` | `struct` | Scalar | Crisis definitions (see below). |

### Field dependencies

* Supply `IndexName` and `IndexReturns` together.
* Supply `StateVariables` and `StateVariableNames` together.
* Supply `Currency` if any monetary field is present.

### Balance sheet

All supplied amounts must share the same accounting basis.

| Supplied fields | Missing field derived |
| --- | --- |
| `Assets`, `Equity` | `Liabilities = Assets - Equity` |
| `Assets`, `Liabilities` | `Equity = Assets - Liabilities` |
| `Equity`, `Liabilities` | `Assets = Equity + Liabilities` |

* If all three fields are supplied, `Assets = Liabilities + Equity` must hold within numerical tolerance wherever all three values are observed.
* Derived values must satisfy the same constraints as supplied values. Missing operands propagate `NaN`; a pair without jointly observed values cannot provide the third field.
* Missing cells in supplied fields are not reconstructed.

### Distress dates

* Nonmissing default and insolvency dates must match entries in `Dates`.
* Use `NaT` if no exclusion date is known within the sample.
* Firm-specific financial matrices must contain `NaN` for the affected firm from its default exclusion date onward (inclusive).
* Insolvency dates do not require masking financial observations.

## 3. Groups (optional)

`G` is the number of groups.

| Field | Type | Size | Description |
| --- | --- | --- | --- |
| `Names` | `string` | G × 1 | Unique group names. |
| `ShortNames` | `string` | G × 1 | Unique group abbreviations. |
| `Membership` | `double` | 1 × N | Integer group indices from 1 through G. |

Every firm belongs to one group, and every group must have at least one member. Membership is static; firms need not be contiguous.

```matlab
dataset.Groups.Names = ["Commercial Banks"; "Investment Banks"; "Insurance"];
dataset.Groups.ShortNames = ["CB"; "IB"; "INS"];
dataset.Groups.Membership = [1 1 2 3 2 3];
```

## 4. Crises (optional)

`C` is the number of crises.

| Field | Type | Size | Description |
| --- | --- | --- | --- |
| `Type` | `string` | Scalar | `"events"` or `"ranges"`. |
| `Names` | `string` | C × 1 | Unique crisis names. |
| `StartDates` | `datetime` | C × 1 | Inclusive start dates. |
| `EndDates` | `datetime` | C × 1 | Inclusive end dates. |

* Dates must not be `NaT`; each start must precede or equal its end.
* Events: start and end dates must be equal and match an observation date.
* Ranges: each range must include at least one observation date. Ranges may overlap.

## 5. Example

Given prepared `dates`, `firm_names` and `returns`, with no known default exclusions:

```matlab
dataset = struct();
dataset.SchemaVersion = 1;
dataset.Dates = dates;
dataset.FirmNames = firm_names;
dataset.Returns = returns;
dataset.DefaultDates = NaT(1,numel(firm_names));

save("Datasets/PreparedDataset.mat","dataset");
```
