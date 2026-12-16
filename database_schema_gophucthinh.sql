-- =============================================================================
-- HỆ THỐNG SỐ HOÁ QUY TRÌNH SẢN XUẤT VÁN GHÉP & VIÊN NÉN GỖ
-- Doanh nghiệp: CÔNG TY CP SX DV & TM PHÚC THỊNH (www.gophucthinh.com)
-- Hệ quản trị CSDL: PostgreSQL 16+
-- Kiến trúc: 16 bảng chuẩn hoá 3NF + Định mức & Cảnh báo Hao hụt tự động
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS phucthinh_mes;
SET search_path TO phucthinh_mes, public;

-- -----------------------------------------------------------------------------
-- 1. CÁC KIỂU DỮ LIỆU ENUM CHUẨN HOÁ NGÀNH GỖ VÁN GHÉP
-- -----------------------------------------------------------------------------
CREATE TYPE market_type_enum AS ENUM ('DOMESTIC', 'EXPORT');
CREATE TYPE product_line_enum AS ENUM ('FINGER', 'FINGER_LONG_3000_4500', 'S4S', 'SOLID', 'WOOD_PELLET');
CREATE TYPE surface_grade_enum AS ENUM ('AA', 'AB', 'AC', 'BC', 'CC', 'CUSTOM');
CREATE TYPE joint_type_enum AS ENUM ('FINGER_VERTICAL', 'FINGER_HORIZONTAL', 'SOLID_EDGE', 'S4S_PLANED', 'NONE');
CREATE TYPE order_status_enum AS ENUM ('DRAFT', 'CONFIRMED', 'IN_PRODUCTION', 'QC_HOLD', 'READY_TO_SHIP', 'SHIPPED', 'CANCELLED');
CREATE TYPE wo_status_enum AS ENUM ('PLANNED', 'SAWING', 'KILN_DRYING', 'GLUING_PRESSING', 'S4S_FINISHING', 'QC_INSPECTION', 'COMPLETED', 'CANCELLED');
CREATE TYPE batch_status_enum AS ENUM ('IN_STOCK', 'IN_PROCESS', 'CONSUMED', 'REJECTED');
CREATE TYPE prod_stage_enum AS ENUM ('PLANING_4SIDE', 'FINGER_JOINT', 'EDGE_GLUING_PRESS', 'S4S_FINISHING', 'SANDING', 'CUT_TO_SIZE');
CREATE TYPE workshop_enum AS ENUM ('SAWING', 'KILN_DRYING', 'GLUING_S4S', 'PELLET', 'WAREHOUSE');
CREATE TYPE alert_severity_enum AS ENUM ('OK', 'WARNING', 'CRITICAL');

-- -----------------------------------------------------------------------------
-- 2. PHÂN HỆ DANH MỤC, ĐƠN HÀNG & ĐỊNH MỨC CHUẨN (MASTER DATA & NORMS)
-- -----------------------------------------------------------------------------

CREATE TABLE customers (
    customer_id     BIGSERIAL PRIMARY KEY,
    customer_code   VARCHAR(30) NOT NULL UNIQUE,
    company_name    VARCHAR(200) NOT NULL,
    market_type     market_type_enum NOT NULL DEFAULT 'DOMESTIC',
    country         VARCHAR(80) NOT NULL DEFAULT 'Vietnam',
    contact_person  VARCHAR(120),
    phone           VARCHAR(40),
    email           VARCHAR(120),
    tax_code        VARCHAR(40),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE product_skus (
    sku_id          BIGSERIAL PRIMARY KEY,
    sku_code        VARCHAR(50) NOT NULL UNIQUE,
    product_line    product_line_enum NOT NULL,
    wood_species    VARCHAR(80) NOT NULL DEFAULT 'Rubberwood (Gỗ cao su)',
    surface_grade   surface_grade_enum NOT NULL DEFAULT 'AA',
    joint_type      joint_type_enum NOT NULL DEFAULT 'FINGER_VERTICAL',
    thickness_mm    NUMERIC(6,2) NOT NULL CHECK (thickness_mm > 0),
    width_mm        NUMERIC(8,2) NOT NULL CHECK (width_mm > 0),
    length_mm       NUMERIC(8,2) NOT NULL CHECK (length_mm > 0),
    target_mc_min   NUMERIC(4,2) NOT NULL DEFAULT 8.00,
    target_mc_max   NUMERIC(4,2) NOT NULL DEFAULT 12.00,
    std_volume_m3   NUMERIC(12,6) GENERATED ALWAYS AS (
                        (thickness_mm * width_mm * length_mm) / 1000000000.0
                    ) STORED,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Bảng Định mức Thu hồi Chuẩn & Ngưỡng Cảnh báo (VD: 100 tấn gỗ -> định mức 80%)
CREATE TABLE production_norms (
    norm_id                BIGSERIAL PRIMARY KEY,
    norm_code              VARCHAR(40) NOT NULL UNIQUE,
    product_line           product_line_enum NOT NULL,
    workshop_code          workshop_enum NOT NULL,
    wood_species           VARCHAR(80) NOT NULL DEFAULT 'Rubberwood (Gỗ cao su)',
    measure_unit           VARCHAR(15) NOT NULL DEFAULT 'TON' CHECK (measure_unit IN ('TON', 'KG', 'M3')),
    expected_yield_pct     NUMERIC(5,2) NOT NULL CHECK (expected_yield_pct > 0 AND expected_yield_pct <= 100),
    warning_threshold_pct  NUMERIC(5,2) NOT NULL CHECK (warning_threshold_pct > 0 AND warning_threshold_pct <= expected_yield_pct),
    critical_threshold_pct NUMERIC(5,2) NOT NULL CHECK (critical_threshold_pct > 0 AND critical_threshold_pct <= warning_threshold_pct),
    effective_from         DATE NOT NULL DEFAULT CURRENT_DATE,
    is_active              BOOLEAN NOT NULL DEFAULT TRUE,
    notes                  TEXT
);

CREATE TABLE sales_orders (
    order_id        BIGSERIAL PRIMARY KEY,
    order_no        VARCHAR(40) NOT NULL UNIQUE,
    customer_id     BIGINT NOT NULL REFERENCES customers(customer_id),
    order_date      DATE NOT NULL DEFAULT CURRENT_DATE,
    due_date        DATE NOT NULL,
    currency        VARCHAR(10) NOT NULL DEFAULT 'VND',
    status          order_status_enum NOT NULL DEFAULT 'CONFIRMED',
    notes           TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE order_items (
    order_item_id   BIGSERIAL PRIMARY KEY,
    order_id        BIGINT NOT NULL REFERENCES sales_orders(order_id) ON DELETE CASCADE,
    sku_id          BIGINT NOT NULL REFERENCES product_skus(sku_id),
    qty_pcs         INTEGER NOT NULL CHECK (qty_pcs > 0),
    target_vol_m3   NUMERIC(12,4) NOT NULL CHECK (target_vol_m3 > 0),
    unit_price      NUMERIC(14,2) NOT NULL CHECK (unit_price >= 0),
    custom_spec     TEXT
);

CREATE TABLE work_orders (
    wo_id           BIGSERIAL PRIMARY KEY,
    wo_code         VARCHAR(40) NOT NULL UNIQUE,
    order_item_id   BIGINT REFERENCES order_items(order_item_id),
    sku_id          BIGINT NOT NULL REFERENCES product_skus(sku_id),
    norm_id         BIGINT REFERENCES production_norms(norm_id),
    target_pcs      INTEGER NOT NULL CHECK (target_pcs > 0),
    target_vol_m3   NUMERIC(12,4) NOT NULL CHECK (target_vol_m3 > 0),
    planned_start   DATE NOT NULL,
    planned_end     DATE NOT NULL,
    status          wo_status_enum NOT NULL DEFAULT 'PLANNED',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- -----------------------------------------------------------------------------
-- 3. PHÂN HỆ NGUYÊN LIỆU GỖ TRÒN & XƯỞNG CƯA (RAW WOOD & SAWING)
-- -----------------------------------------------------------------------------

CREATE TABLE suppliers (
    supplier_id     BIGSERIAL PRIMARY KEY,
    supplier_code   VARCHAR(30) NOT NULL UNIQUE,
    supplier_name   VARCHAR(200) NOT NULL,
    region_origin   VARCHAR(120),
    fsc_certified   BOOLEAN NOT NULL DEFAULT FALSE,
    phone           VARCHAR(40),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE raw_wood_batches (
    batch_id        BIGSERIAL PRIMARY KEY,
    qr_batch_code   VARCHAR(60) NOT NULL UNIQUE,
    supplier_id     BIGINT NOT NULL REFERENCES suppliers(supplier_id),
    wood_species    VARCHAR(80) NOT NULL DEFAULT 'Rubberwood (Gỗ cao su)',
    received_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    truck_plate     VARCHAR(30),
    weight_kg       NUMERIC(12,2) NOT NULL CHECK (weight_kg > 0),
    volume_m3       NUMERIC(12,4) NOT NULL CHECK (volume_m3 > 0),
    avg_diameter_cm NUMERIC(5,2),
    unit_cost_vnd   NUMERIC(14,2) NOT NULL CHECK (unit_cost_vnd >= 0),
    status          batch_status_enum NOT NULL DEFAULT 'IN_STOCK'
);

CREATE TABLE machines (
    machine_id      BIGSERIAL PRIMARY KEY,
    machine_code    VARCHAR(30) NOT NULL UNIQUE,
    machine_name    VARCHAR(120) NOT NULL,
    workshop_code   workshop_enum NOT NULL,
    capacity_desc   VARCHAR(100),
    is_active       BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE sawing_logs (
    sawing_id         BIGSERIAL PRIMARY KEY,
    wo_id             BIGINT NOT NULL REFERENCES work_orders(wo_id),
    raw_batch_id      BIGINT NOT NULL REFERENCES raw_wood_batches(batch_id),
    machine_id        BIGINT REFERENCES machines(machine_id),
    norm_id           BIGINT REFERENCES production_norms(norm_id),
    shift_date        DATE NOT NULL DEFAULT CURRENT_DATE,
    operator_code     VARCHAR(30) NOT NULL,
    input_weight_ton  NUMERIC(12,3) NOT NULL CHECK (input_weight_ton > 0),
    output_weight_ton NUMERIC(12,3) NOT NULL CHECK (output_weight_ton >= 0),
    input_log_m3      NUMERIC(12,4) NOT NULL CHECK (input_log_m3 > 0),
    output_lumber_m3  NUMERIC(12,4) NOT NULL CHECK (output_lumber_m3 >= 0),
    yield_weight_pct  NUMERIC(5,2) GENERATED ALWAYS AS (
                          ROUND((output_weight_ton / NULLIF(input_weight_ton, 0)) * 100.0, 2)
                      ) STORED,
    yield_vol_pct     NUMERIC(5,2) GENERATED ALWAYS AS (
                          ROUND((output_lumber_m3 / NULLIF(input_log_m3, 0)) * 100.0, 2)
                      ) STORED,
    waste_slab_kg     NUMERIC(10,2) NOT NULL DEFAULT 0,
    sawdust_kg        NUMERIC(10,2) NOT NULL DEFAULT 0,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- -----------------------------------------------------------------------------
-- 4. PHÂN HỆ XƯỞNG SẤY & XƯỞNG GHÉP (KILN DRYING & PANEL PRODUCTION)
-- -----------------------------------------------------------------------------

CREATE TABLE kiln_drying_batches (
    kiln_batch_id    BIGSERIAL PRIMARY KEY,
    kiln_batch_code  VARCHAR(50) NOT NULL UNIQUE,
    sawing_id        BIGINT NOT NULL REFERENCES sawing_logs(sawing_id),
    machine_id       BIGINT NOT NULL REFERENCES machines(machine_id),
    chemical_treated BOOLEAN NOT NULL DEFAULT TRUE,
    started_at       TIMESTAMPTZ NOT NULL,
    ended_at         TIMESTAMPTZ,
    start_mc_pct     NUMERIC(5,2) NOT NULL CHECK (start_mc_pct > 0),
    final_mc_pct     NUMERIC(5,2),
    avg_temp_c       NUMERIC(5,2),
    input_wet_m3     NUMERIC(12,4) NOT NULL CHECK (input_wet_m3 > 0),
    output_dried_m3  NUMERIC(12,4),
    approved_for_use BOOLEAN NOT NULL DEFAULT FALSE,
    CHECK (final_mc_pct IS NULL OR (final_mc_pct >= 0 AND final_mc_pct <= 100))
);

CREATE TABLE glue_materials (
    glue_lot_id     BIGSERIAL PRIMARY KEY,
    glue_lot_code   VARCHAR(50) NOT NULL UNIQUE,
    glue_type       VARCHAR(60) NOT NULL, -- VD: Keo sữa D4, Keo EPI 2 thành phần
    supplier_name   VARCHAR(150),
    received_kg     NUMERIC(10,2) NOT NULL CHECK (received_kg > 0),
    remaining_kg    NUMERIC(10,2) NOT NULL CHECK (remaining_kg >= 0),
    expiry_date     DATE NOT NULL
);

CREATE TABLE panel_production_logs (
    prod_log_id     BIGSERIAL PRIMARY KEY,
    wo_id           BIGINT NOT NULL REFERENCES work_orders(wo_id),
    kiln_batch_id   BIGINT NOT NULL REFERENCES kiln_drying_batches(kiln_batch_id),
    machine_id      BIGINT REFERENCES machines(machine_id),
    glue_lot_id     BIGINT REFERENCES glue_materials(glue_lot_id),
    norm_id         BIGINT REFERENCES production_norms(norm_id),
    stage_code      prod_stage_enum NOT NULL,
    shift_date      DATE NOT NULL DEFAULT CURRENT_DATE,
    operator_code   VARCHAR(30) NOT NULL,
    input_dried_m3  NUMERIC(12,4) NOT NULL CHECK (input_dried_m3 > 0),
    output_pcs      INTEGER NOT NULL CHECK (output_pcs >= 0),
    output_vol_m3   NUMERIC(12,4) NOT NULL CHECK (output_vol_m3 >= 0),
    glue_used_kg    NUMERIC(10,2) NOT NULL DEFAULT 0,
    shavings_kg     NUMERIC(10,2) NOT NULL DEFAULT 0,
    downtime_min    INTEGER NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- -----------------------------------------------------------------------------
-- 5. PHÂN HỆ QC, CẢNH BÁO ĐỊNH MỨC, KHO THÀNH PHẨM, XUẤT HÀNG & VIÊN NÉN
-- -----------------------------------------------------------------------------

CREATE TABLE qc_inspections (
    qc_id                BIGSERIAL PRIMARY KEY,
    prod_log_id          BIGINT NOT NULL REFERENCES panel_production_logs(prod_log_id),
    inspector_code       VARCHAR(30) NOT NULL,
    inspected_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    measured_mc_pct      NUMERIC(5,2) NOT NULL,
    dimension_tol_ok     BOOLEAN NOT NULL DEFAULT TRUE,
    joint_bond_ok        BOOLEAN NOT NULL DEFAULT TRUE,
    surface_grade_actual surface_grade_enum NOT NULL,
    pass_pcs             INTEGER NOT NULL CHECK (pass_pcs >= 0),
    rework_pcs           INTEGER NOT NULL DEFAULT 0 CHECK (rework_pcs >= 0),
    reject_pcs           INTEGER NOT NULL DEFAULT 0 CHECK (reject_pcs >= 0),
    defect_notes         TEXT,
    photo_url            TEXT
);

-- Bảng Nhật ký Cảnh báo Sai lệch Định mức (Tự động sinh khi thực tế < định mức)
CREATE TABLE yield_variance_alerts (
    alert_id            BIGSERIAL PRIMARY KEY,
    wo_id               BIGINT NOT NULL REFERENCES work_orders(wo_id),
    norm_id             BIGINT NOT NULL REFERENCES production_norms(norm_id),
    workshop_code       workshop_enum NOT NULL,
    source_record_id    BIGINT NOT NULL, -- sawing_id hoặc prod_log_id
    measure_unit        VARCHAR(15) NOT NULL DEFAULT 'TON',
    input_qty           NUMERIC(12,3) NOT NULL,
    expected_output_qty NUMERIC(12,3) NOT NULL, -- VD: 100 tấn * 80% = 80 tấn
    actual_output_qty   NUMERIC(12,3) NOT NULL, -- VD: thực tế 72 tấn
    variance_qty        NUMERIC(12,3) GENERATED ALWAYS AS (actual_output_qty - expected_output_qty) STORED,
    expected_yield_pct  NUMERIC(5,2) NOT NULL,
    actual_yield_pct    NUMERIC(5,2) NOT NULL,
    variance_pct        NUMERIC(6,2) GENERATED ALWAYS AS (actual_yield_pct - expected_yield_pct) STORED,
    severity            alert_severity_enum NOT NULL,
    root_cause_note     TEXT,
    resolved_by         VARCHAR(60),
    resolved_at         TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE finished_goods_pallets (
    pallet_id       BIGSERIAL PRIMARY KEY,
    qr_pallet_code  VARCHAR(60) NOT NULL UNIQUE,
    wo_id           BIGINT NOT NULL REFERENCES work_orders(wo_id),
    sku_id          BIGINT NOT NULL REFERENCES product_skus(sku_id),
    qc_id           BIGINT NOT NULL REFERENCES qc_inspections(qc_id),
    bin_location    VARCHAR(30) NOT NULL, -- VD: KHO-TP-A01-02
    qty_pcs         INTEGER NOT NULL CHECK (qty_pcs > 0),
    volume_m3       NUMERIC(12,4) NOT NULL CHECK (volume_m3 > 0),
    packed_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    status          VARCHAR(20) NOT NULL DEFAULT 'IN_STOCK'
                    CHECK (status IN ('IN_STOCK', 'RESERVED', 'SHIPPED'))
);

CREATE TABLE shipments (
    shipment_id     BIGSERIAL PRIMARY KEY,
    shipment_no     VARCHAR(40) NOT NULL UNIQUE,
    order_id        BIGINT NOT NULL REFERENCES sales_orders(order_id),
    shipped_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    container_no    VARCHAR(40),
    seal_no         VARCHAR(40),
    vehicle_plate   VARCHAR(30),
    export_docs     JSONB, -- Packing List, CO, Phytosanitary, Fumigation
    status          VARCHAR(20) NOT NULL DEFAULT 'DISPATCHED'
);

CREATE TABLE shipment_pallets (
    shipment_id     BIGINT NOT NULL REFERENCES shipments(shipment_id) ON DELETE CASCADE,
    pallet_id       BIGINT NOT NULL REFERENCES finished_goods_pallets(pallet_id),
    PRIMARY KEY (shipment_id, pallet_id)
);

CREATE TABLE pellet_batches (
    pellet_batch_id  BIGSERIAL PRIMARY KEY,
    pellet_lot_code  VARCHAR(50) NOT NULL UNIQUE,
    source_sawing_id BIGINT REFERENCES sawing_logs(sawing_id),
    prod_date        DATE NOT NULL DEFAULT CURRENT_DATE,
    raw_waste_kg     NUMERIC(12,2) NOT NULL CHECK (raw_waste_kg > 0),
    output_pellet_kg NUMERIC(12,2) NOT NULL CHECK (output_pellet_kg > 0),
    moisture_pct     NUMERIC(4,2) CHECK (moisture_pct <= 12.0),
    ash_pct          NUMERIC(4,2),
    calorific_kcal   NUMERIC(7,2),
    bag_type         VARCHAR(40) DEFAULT 'Jumbo 1000kg'
);

-- -----------------------------------------------------------------------------
-- 6. TRIGGER TỰ ĐỘNG SO SÁNH ĐỊNH MỨC & PHÁT CẢNH BÁO HAO HỤT (VD: 100 TẤN × 80%)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_check_sawing_yield_alert()
RETURNS TRIGGER AS $$
DECLARE
    v_norm RECORD;
    v_expected_out NUMERIC(12,3);
    v_actual_pct NUMERIC(5,2);
    v_sev alert_severity_enum;
BEGIN
    IF NEW.norm_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT * INTO v_norm FROM production_norms WHERE norm_id = NEW.norm_id AND is_active = TRUE;
    IF NOT FOUND THEN
        RETURN NEW;
    END IF;

    v_expected_out := ROUND(NEW.input_weight_ton * (v_norm.expected_yield_pct / 100.0), 3);
    v_actual_pct   := ROUND((NEW.output_weight_ton / NULLIF(NEW.input_weight_ton, 0)) * 100.0, 2);

    IF v_actual_pct < v_norm.critical_threshold_pct THEN
        v_sev := 'CRITICAL';
    ELSIF v_actual_pct < v_norm.warning_threshold_pct THEN
        v_sev := 'WARNING';
    ELSE
        v_sev := 'OK';
    END IF;

    IF v_sev IN ('WARNING', 'CRITICAL') THEN
        INSERT INTO yield_variance_alerts (
            wo_id, norm_id, workshop_code, source_record_id, measure_unit,
            input_qty, expected_output_qty, actual_output_qty,
            expected_yield_pct, actual_yield_pct, severity
        ) VALUES (
            NEW.wo_id, NEW.norm_id, 'SAWING', NEW.sawing_id, v_norm.measure_unit,
            NEW.input_weight_ton, v_expected_out, NEW.output_weight_ton,
            v_norm.expected_yield_pct, v_actual_pct, v_sev
        );
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_sawing_yield_alert
AFTER INSERT OR UPDATE OF input_weight_ton, output_weight_ton, norm_id
ON sawing_logs
FOR EACH ROW
EXECUTE FUNCTION fn_check_sawing_yield_alert();

-- -----------------------------------------------------------------------------
-- 7. CHỈ MỤC TỐI ƯU & VIEW BÁO CÁO SO SÁNH ĐỊNH MỨC VS THỰC TẾ
-- -----------------------------------------------------------------------------
CREATE INDEX idx_wo_status ON work_orders(status, planned_start);
CREATE INDEX idx_sawing_wo ON sawing_logs(wo_id, shift_date);
CREATE INDEX idx_kiln_mc ON kiln_drying_batches(approved_for_use, final_mc_pct);
CREATE INDEX idx_panel_wo_stage ON panel_production_logs(wo_id, stage_code);
CREATE INDEX idx_pallet_sku_status ON finished_goods_pallets(sku_id, status);
CREATE INDEX idx_alerts_severity ON yield_variance_alerts(severity, created_at DESC);

-- View so sánh trực quan Định mức dự kiến vs Thực tế theo từng Lệnh SX (VD: 100 tấn -> 80% = 80 tấn)
CREATE OR REPLACE VIEW v_yield_norm_comparison AS
SELECT
    w.wo_code,
    s.sku_code,
    s.product_line,
    n.norm_code,
    n.expected_yield_pct,
    n.warning_threshold_pct,
    n.critical_threshold_pct,
    COALESCE(SUM(sw.input_weight_ton), 0) AS actual_input_ton,
    ROUND(COALESCE(SUM(sw.input_weight_ton), 0) * (n.expected_yield_pct / 100.0), 2) AS expected_output_ton,
    COALESCE(SUM(sw.output_weight_ton), 0) AS actual_output_ton,
    ROUND(
        COALESCE(SUM(sw.output_weight_ton), 0)
        - (COALESCE(SUM(sw.input_weight_ton), 0) * (n.expected_yield_pct / 100.0)),
        2
    ) AS variance_ton,
    ROUND(
        (COALESCE(SUM(sw.output_weight_ton), 0) / NULLIF(SUM(sw.input_weight_ton), 0)) * 100.0,
        2
    ) AS actual_yield_pct,
    CASE
        WHEN SUM(sw.input_weight_ton) IS NULL OR SUM(sw.input_weight_ton) = 0 THEN 'NO_DATA'
        WHEN ((SUM(sw.output_weight_ton) / SUM(sw.input_weight_ton)) * 100.0) < n.critical_threshold_pct THEN 'CRITICAL'
        WHEN ((SUM(sw.output_weight_ton) / SUM(sw.input_weight_ton)) * 100.0) < n.warning_threshold_pct THEN 'WARNING'
        ELSE 'OK'
    END AS alert_status
FROM work_orders w
JOIN product_skus s ON s.sku_id = w.sku_id
LEFT JOIN production_norms n ON n.norm_id = w.norm_id
LEFT JOIN sawing_logs sw ON sw.wo_id = w.wo_id
GROUP BY w.wo_code, s.sku_code, s.product_line,
         n.norm_code, n.expected_yield_pct, n.warning_threshold_pct, n.critical_threshold_pct;

-- Dữ liệu định mức mẫu (VD: 100 tấn gỗ định mức 80% -> Cảnh báo vàng <78%, Báo động đỏ <75%)
INSERT INTO production_norms (
    norm_code, product_line, workshop_code, wood_species, measure_unit,
    expected_yield_pct, warning_threshold_pct, critical_threshold_pct, notes
) VALUES
    ('NORM-SAW-FJ-80', 'FINGER', 'SAWING', 'Rubberwood (Gỗ cao su)', 'TON', 80.00, 78.00, 75.00,
     'Định mức chuẩn: 100 tấn gỗ đầu vào dự kiến thu hồi 80 tấn (80%). Dưới 78% cảnh báo vàng, dưới 75% báo động đỏ.'),
    ('NORM-GLUE-S4S-85', 'S4S', 'GLUING_S4S', 'Rubberwood (Gỗ cao su)', 'M3', 85.00, 82.00, 79.00,
     'Định mức xưởng ghép & bào S4S từ phôi khô sau sấy.'),
    ('NORM-PELLET-90', 'WOOD_PELLET', 'PELLET', 'Rubberwood (Gỗ cao su)', 'TON', 90.00, 87.00, 84.00,
     'Định mức ép viên nén gỗ từ phế phẩm dăm/mùn cưa khô.')
ON CONFLICT (norm_code) DO NOTHING;
