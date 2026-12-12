-- Merchant Catalog Items schema
-- Normalizes merchant product feeds and offline scanned items to support fast receipt resolution

CREATE TABLE public.merchant_catalog_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    merchant_name TEXT NOT NULL,
    sku TEXT,
    barcode TEXT,
    raw_item_key TEXT,
    clean_name TEXT NOT NULL,
    category TEXT,
    source TEXT NOT NULL, -- 'open_food_facts', 'impact_feed', 'awin_feed', 'user_confirmed'
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,

    -- Ensure at least one lookup key exists
    CONSTRAINT merchant_catalog_items_lookup_key_check CHECK (
        sku IS NOT NULL OR
        barcode IS NOT NULL OR
        raw_item_key IS NOT NULL
    )
);

-- Indexes for fast lookups during receipt scanning
CREATE INDEX idx_merchant_catalog_items_barcode ON public.merchant_catalog_items(barcode) WHERE barcode IS NOT NULL;
CREATE INDEX idx_merchant_catalog_items_sku ON public.merchant_catalog_items(sku) WHERE sku IS NOT NULL;
CREATE INDEX idx_merchant_catalog_items_raw_item_key ON public.merchant_catalog_items(raw_item_key) WHERE raw_item_key IS NOT NULL;
CREATE INDEX idx_merchant_catalog_items_merchant_name ON public.merchant_catalog_items(merchant_name);

-- RLS Policies (read-only for authenticated users, service role handles inserts)
ALTER TABLE public.merchant_catalog_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Enable read access for authenticated users"
    ON public.merchant_catalog_items
    FOR SELECT
    TO authenticated
    USING (true);
