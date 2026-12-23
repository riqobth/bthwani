# Synthetic payment read faults

The isolated payment simulator can schedule one unavailable or delayed read
for an existing transfer. Only the simulator administrator can schedule it.
A subsequent read retains the original transfer and reference. An unavailable
read must not post a financial effect. Faults are bounded to two seconds and
are consumed once. This facility never enables a real provider.
