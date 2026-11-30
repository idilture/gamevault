SET search_path = gamevault;

CREATE TABLE product_key (
    key_code     text        PRIMARY KEY CHECK (key_code ~ '^[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}$'),
    product_id   bigint      NOT NULL REFERENCES product,
    key_status   text        NOT NULL DEFAULT 'unused' CHECK (key_status IN ('unused','redeemed','revoked')),
    generated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE wishlist (
    user_id    bigint      NOT NULL REFERENCES app_user,
    product_id bigint      NOT NULL REFERENCES product,
    added_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, product_id)
);

CREATE TABLE cart_item (
    user_id    bigint      NOT NULL REFERENCES app_user,
    product_id bigint      NOT NULL REFERENCES product,
    added_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, product_id)
);

CREATE TABLE orders (
    order_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    bigint      NOT NULL REFERENCES app_user,
    created_at timestamptz NOT NULL DEFAULT now(),
    status     text        NOT NULL DEFAULT 'paid' CHECK (status IN ('paid','partially_refunded','refunded'))
);

CREATE TABLE order_line (
    order_id   bigint        NOT NULL REFERENCES orders ON DELETE CASCADE,
    line_no    smallint      NOT NULL CHECK (line_no > 0),
    product_id bigint        NOT NULL REFERENCES product,
    unit_price numeric(10,2) NOT NULL CHECK (unit_price >= 0),
    gift_to    bigint        REFERENCES app_user,
    PRIMARY KEY (order_id, line_no)
);

CREATE TABLE license (
    license_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id     bigint      NOT NULL REFERENCES app_user,
    product_id  bigint      NOT NULL REFERENCES product,
    acquired_at timestamptz NOT NULL DEFAULT now(),
    status      text        NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked')),
    order_id    bigint,
    line_no     smallint,
    key_code    text UNIQUE REFERENCES product_key,
    FOREIGN KEY (order_id, line_no) REFERENCES order_line,
    CONSTRAINT ck_license_one_source CHECK (num_nonnulls(order_id, key_code) = 1),
    CONSTRAINT ck_license_line_pair  CHECK ((order_id IS NULL) = (line_no IS NULL))
);

CREATE TABLE refund_req (
    refund_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id     bigint      NOT NULL,
    line_no      smallint    NOT NULL,
    requested_at timestamptz NOT NULL DEFAULT now(),
    status       text        NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
    admin_id     bigint      REFERENCES admin,
    decided_at   timestamptz,
    FOREIGN KEY (order_id, line_no) REFERENCES order_line,
    CONSTRAINT ck_refund_decision CHECK ((status = 'pending') = (admin_id IS NULL AND decided_at IS NULL))
);
