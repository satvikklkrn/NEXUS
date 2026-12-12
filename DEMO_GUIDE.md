# Vya.pora — Hackathon Demonstration Guide (HackIgnite 1.0 PS05)

**App Name:** Vya.pora  
**Tagline:** *Sync it, Trust it....*

## Pre-Demo Setup
1. **Terminal 1 (FastAPI Backend)**:
   ```powershell
   cd D:\Vya.pora\backend
   D:\Vya.pora\backend\.venv\Scripts\uvicorn.exe app.main:app --reload --host 0.0.0.0 --port 8000
   ```
2. **Terminal 2 (Flutter Web on fixed port 8080)**:
   ```powershell
   cd D:\Vya.pora\frontend
   D:\flutter\bin\flutter.bat run -d chrome --web-port=8080
   ```
   *(Optional)* In **Settings → Hackathon Demo Mode**, tap **Load Isolated Demo Store** to preview pre-populated data in `vyapora_demo.db` / `vyapora_demo_idb` without touching real merchant records.

## 17-Step Live Demo Sequence
1. **Dashboard**: Show live KPI cards, low-stock alerts, cashflow chart, and sync badge.
2. **Add Customer**: Open **Customers** → tap **Add Customer** → save a new customer.
3. **Add Inventory**: Open **Inventory** → tap **Add Product** → save a product with selling price and low-stock threshold.
4. **Create Credit Bill**: Open **Billing** → select customer & product quantities → choose **Full Credit (Khata)** or **Partial Payment** → complete bill.
5. **Verify Stock Deduction**: Open **Inventory** to show automatic stock deduction.
6. **Open Customer Khata**: Open **Customers** → tap the customer to view total credit, payments, and outstanding balance.
7. **Record Partial Payment**: Open **Payments** → select customer → enter partial amount (UPI/Cash) → confirm.
8. **Verify Updated Balance**: Confirm outstanding balance decreased accurately.
9. **Turn On Airplane Mode / Stop Backend**: Disconnect internet (or stop uvicorn) → status updates to *Offline / Server Unavailable*.
10. **Create Offline Transaction**: Record another sale or payment offline; notice pending sync count increments.
11. **Restart / Refresh**: Refresh Chrome (`F5` on `--web-port=8080`) or restart the Android app.
12. **Demonstrate Local Persistence**: Confirm all customers, inventory, balances, and pending outbox operations are still present.
13. **Restore Internet / Restart Backend**: Reconnect network / restart uvicorn.
14. **Synchronize**: Open **Sync** → tap **Sync Now** → pending operations transition to `synced`.
15. **Duplicate Prevention**: Re-submitting any already-processed `operation_id` returns `duplicate` without double-counting.
16. **Reports Dashboard**: Open **Reports** → switch between Daily/Monthly reports, charts, and **Export CSV / PDF**.
17. **Payment Reminder**: In **Reports → Customer Outstanding**, tap **Remind** → switch between English/Hindi/Kannada, edit, and **Copy / Share**.

