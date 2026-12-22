# Cash checkout confirmation

[Commerce #52](https://github.com/riqobth/bthwani/issues/52) owns decision 47.
Before three verified successful orders, a Customer choosing cash confirms the
reviewed order in the app. Changing its contents or destination requires a new
confirmation. No human call is required. Qualified Customers have no routine
cash confirmation step.

A missing confirmation must leave stock, orders and money unchanged. A saved
review retains confirmation with the original request. Retry returns the
original order without a duplicate effect. Account changes and failed
qualification reads must not reuse a confirmation.

Cash is the available risk signal for this increment. Exceptional review,
appeal, non-returnable items and zero-payment qualification remain open.
