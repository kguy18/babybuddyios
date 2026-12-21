# Growth charts

Trends draws weight, length/height and head circumference from the records already synced
into `LocalEntity`, with their own period picker (30 days, 90 days, 1 year, All). Each point
is a real record: no zero-filled days, averages or smoothing.

## Units

Baby Buddy stores a bare number with no unit. Like the volume unit, the growth units in
Growth settings (kg, g or lb; cm or in) only label the records, which are never converted.
They default to kg and cm, the units the server's own growth reports assume. The WHO curves,
published in kg and cm, are converted into the chosen units.

## WHO percentiles

Off until turned on per child in Growth settings, where you also pick the girls' or boys'
standard: the API has no field for a child's sex. Ages count from the child's `due_date` when
the server sends one later than the birth date, as the server's reports do; otherwise from the
birth date. Curves show P3, P15, P50, P85 and P97 for ages 0 to 1856 days and are never
extrapolated. Length and standing height are separate lines either side of day 730, as WHO
publishes them. The app never interprets a measurement against the curves: no labels, alerts
or percentile for the child.

## Data

`Sources/Resources/who-growth-reference.json` holds the WHO Child Growth Standards' expanded
daily tables (LMS and the five centiles) for both sexes, with each source XLSX URL and its
SHA-256, retrieved 2026-10-27. WHO is the source of the data and does not endorse the app. To
rebuild it, download the six XLSX files to one folder and run
`python3 scripts/import-who-growth.py <folder>`. `WHOGrowthReferenceTests` checks every
published centile against its LMS coefficients.
