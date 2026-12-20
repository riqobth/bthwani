# Plan
Fulfillment owns the immutable maintenance record. The Operator uses the existing fleet workspace and Ant Design controls. The write captures the current vehicle under a row lock. No maintenance entry changes dispatch eligibility or constitutes roadworthiness certification.

The local FleetOps reference at `a672cd15f38199ae8f32e392a54e08c24999613f`, `server/src/Models/Maintenance.php` and `MaintenanceSchedule.php`, separates completed service from recurring schedules. This increment records completed work. Scheduling, reminders, costs and provider imports remain separate work. No reference code is imported.

The Operator panel uses the existing fleet navigation and labeled controls. The focused browser test verifies recording and recovery after a lost response and reload.
