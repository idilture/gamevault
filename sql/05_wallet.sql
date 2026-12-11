SET search_path = gamevault;

CREATE TABLE wallet (
    wallet_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_kind text NOT NULL CHECK (owner_kind IN ('user','publisher','platform')),
    balance numeric(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_wallet_balance_nonneg CHECK (balance >= 0),
    user_id bigint UNIQUE REFERENCES app_user,
    company_id bigint UNIQUE REFERENCES publisher,
    CONSTRAINT ck_wallet_owner CHECK (
        (owner_kind = 'user' AND user_id IS NOT NULL AND company_id IS NULL) OR
        (owner_kind = 'publisher' AND company_id IS NOT NULL AND user_id IS NULL) OR
        (owner_kind = 'platform' AND user_id IS NULL AND company_id IS NULL))
);
CREATE UNIQUE INDEX ux_wallet_single_platform ON wallet (owner_kind) WHERE owner_kind = 'platform';

-- Every money movement is a row here; the rows of one operation share transfer_id and sum to zero
CREATE TABLE wallet_tx (
    tx_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transfer_id bigint NOT NULL,
    wallet_id bigint NOT NULL REFERENCES wallet,
    amount numeric(12,2) NOT NULL CHECK (amount <> 0),
    tx_type text NOT NULL CHECK (tx_type IN ('topup','purchase','sale_income','market_purchase',
                                                          'market_proceeds','market_fee','refund','payout')),
    created_at timestamptz NOT NULL DEFAULT now(),
    order_id bigint REFERENCES orders,
    refund_id bigint REFERENCES refund_req,
    listing_id bigint REFERENCES listing
);

INSERT INTO wallet (owner_kind) VALUES ('platform');
