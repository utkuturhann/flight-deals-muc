-- Idempotent baseline schema for flight-deals-muc.
-- The initial tables were provisioned in the Neon project; IF NOT EXISTS keeps
-- this migration safe to apply to that existing database as well.

CREATE TABLE IF NOT EXISTS public.destinations (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    iata_code CHAR(3) NOT NULL UNIQUE CHECK (iata_code ~ '^[A-Z]{3}$'),
    city_name TEXT NOT NULL,
    airport_name TEXT,
    country_code CHAR(2) NOT NULL,
    country_name TEXT NOT NULL,
    region TEXT,
    is_popular BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.routes (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    origin_iata CHAR(3) NOT NULL REFERENCES public.destinations(iata_code),
    destination_iata CHAR(3) NOT NULL REFERENCES public.destinations(iata_code),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    priority SMALLINT NOT NULL DEFAULT 100 CHECK (priority BETWEEN 1 AND 1000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (origin_iata <> destination_iata),
    UNIQUE (origin_iata, destination_iata)
);

CREATE TABLE IF NOT EXISTS public.sources (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL UNIQUE,
    source_type TEXT NOT NULL CHECK (source_type IN ('rss', 'flight_search', 'airline', 'other')),
    base_url TEXT NOT NULL,
    terms_url TEXT,
    access_status TEXT NOT NULL DEFAULT 'pending'
      CHECK (access_status IN ('pending', 'allowed', 'prohibited', 'unknown')),
    access_reviewed_at TIMESTAMPTZ,
    robots_reviewed_at TIMESTAMPTZ,
    min_interval_seconds INTEGER NOT NULL DEFAULT 1800
      CHECK (min_interval_seconds >= 60),
    is_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (NOT is_enabled OR access_status = 'allowed')
);

CREATE TABLE IF NOT EXISTS public.search_targets (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    route_id BIGINT NOT NULL REFERENCES public.routes(id) ON DELETE CASCADE,
    trip_type TEXT NOT NULL CHECK (trip_type IN ('one_way', 'round_trip')),
    departure_date DATE NOT NULL,
    return_date DATE,
    adults SMALLINT NOT NULL DEFAULT 1 CHECK (adults BETWEEN 1 AND 9),
    cabin_class TEXT NOT NULL DEFAULT 'economy'
      CHECK (cabin_class IN ('economy', 'premium_economy', 'business', 'first')),
    flexibility_days SMALLINT NOT NULL DEFAULT 0
      CHECK (flexibility_days BETWEEN 0 AND 7),
    status TEXT NOT NULL DEFAULT 'queued'
      CHECK (status IN ('queued', 'in_progress', 'completed', 'failed', 'paused')),
    priority SMALLINT NOT NULL DEFAULT 100 CHECK (priority BETWEEN 1 AND 1000),
    next_check_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_checked_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (
      (trip_type = 'one_way' AND return_date IS NULL) OR
      (trip_type = 'round_trip' AND return_date IS NOT NULL AND return_date > departure_date)
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_search_targets_combination
ON public.search_targets (
    route_id, trip_type, departure_date,
    COALESCE(return_date, DATE '0001-01-01'),
    adults, cabin_class, flexibility_days
);

CREATE TABLE IF NOT EXISTS public.scan_runs (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    status TEXT NOT NULL DEFAULT 'running'
      CHECK (status IN ('running', 'completed', 'partial', 'failed')),
    targets_checked INTEGER NOT NULL DEFAULT 0,
    observations_saved INTEGER NOT NULL DEFAULT 0,
    deals_found INTEGER NOT NULL DEFAULT 0,
    error_count INTEGER NOT NULL DEFAULT 0,
    summary JSONB NOT NULL DEFAULT '{}'::JSONB
);

CREATE TABLE IF NOT EXISTS public.source_fetches (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    scan_run_id BIGINT REFERENCES public.scan_runs(id) ON DELETE SET NULL,
    source_id BIGINT NOT NULL REFERENCES public.sources(id),
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    status TEXT NOT NULL DEFAULT 'running'
      CHECK (status IN ('running', 'success', 'partial', 'failed', 'skipped')),
    records_seen INTEGER NOT NULL DEFAULT 0,
    error_message TEXT
);

CREATE TABLE IF NOT EXISTS public.price_observations (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    search_target_id BIGINT NOT NULL REFERENCES public.search_targets(id) ON DELETE CASCADE,
    source_id BIGINT NOT NULL REFERENCES public.sources(id),
    source_fetch_id BIGINT REFERENCES public.source_fetches(id) ON DELETE SET NULL,
    observed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    price_eur NUMERIC(10,2) NOT NULL CHECK (price_eur >= 0),
    original_price NUMERIC(10,2),
    original_currency CHAR(3),
    booking_url TEXT,
    outbound_departure_at TIMESTAMPTZ,
    return_departure_at TIMESTAMPTZ,
    stop_count SMALLINT CHECK (stop_count >= 0),
    airline_names TEXT[],
    baggage_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    fare_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    raw_data JSONB NOT NULL DEFAULT '{}'::JSONB,
    is_revalidated BOOLEAN NOT NULL DEFAULT FALSE,
    revalidated_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS public.deal_candidates (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    search_target_id BIGINT NOT NULL REFERENCES public.search_targets(id) ON DELETE CASCADE,
    price_observation_id BIGINT NOT NULL REFERENCES public.price_observations(id) ON DELETE CASCADE,
    current_price_eur NUMERIC(10,2) NOT NULL CHECK (current_price_eur >= 0),
    baseline_price_eur NUMERIC(10,2) NOT NULL CHECK (baseline_price_eur > 0),
    discount_percent NUMERIC(5,2) NOT NULL CHECK (discount_percent BETWEEN 0 AND 100),
    deal_level TEXT NOT NULL CHECK (deal_level IN ('watch', 'good', 'excellent')),
    status TEXT NOT NULL DEFAULT 'candidate'
      CHECK (status IN ('candidate', 'qualified', 'published', 'rejected', 'expired', 'unavailable')),
    dedupe_key TEXT NOT NULL UNIQUE,
    first_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    verified_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.published_posts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    deal_candidate_id BIGINT NOT NULL REFERENCES public.deal_candidates(id),
    platform TEXT NOT NULL DEFAULT 'instagram' CHECK (platform IN ('instagram')),
    status TEXT NOT NULL DEFAULT 'pending'
      CHECK (status IN ('pending', 'published', 'failed', 'deleted')),
    caption TEXT,
    image_url TEXT,
    external_media_id TEXT,
    permalink TEXT,
    error_message TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    published_at TIMESTAMPTZ,
    UNIQUE (platform, deal_candidate_id)
);

CREATE TABLE IF NOT EXISTS public.source_items (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_id BIGINT NOT NULL REFERENCES public.sources(id) ON DELETE CASCADE,
    external_id TEXT NOT NULL,
    title TEXT NOT NULL,
    url TEXT,
    summary TEXT,
    published_at TIMESTAMPTZ,
    first_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    raw_data JSONB NOT NULL DEFAULT '{}'::JSONB,
    UNIQUE (source_id, external_id)
);

CREATE INDEX IF NOT EXISTS idx_routes_active_priority
ON public.routes (priority, id) WHERE is_active = TRUE;

CREATE INDEX IF NOT EXISTS idx_search_targets_queue
ON public.search_targets (priority, next_check_at, id) WHERE status = 'queued';

CREATE INDEX IF NOT EXISTS idx_price_observations_target_time
ON public.price_observations (search_target_id, observed_at DESC);

CREATE INDEX IF NOT EXISTS idx_price_observations_source_time
ON public.price_observations (source_id, observed_at DESC);

CREATE INDEX IF NOT EXISTS idx_deal_candidates_status_created
ON public.deal_candidates (status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_published_posts_status
ON public.published_posts (status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_source_items_source_published
ON public.source_items (source_id, published_at DESC);

-- Candidate feeds are inserted disabled. Review terms and reuse rights before
-- changing access_status to 'allowed' and is_enabled to TRUE.
INSERT INTO public.sources
    (name, source_type, base_url, access_status, is_enabled, min_interval_seconds, notes)
VALUES
    ('Travel-Dealz RSS', 'rss', 'https://travel-dealz.de/feed/',
     'pending', FALSE, 1800, 'Candidate only; review current terms and republication rights.'),
    ('Fly4free Europe RSS', 'rss', 'https://www.fly4free.com/flights/flight-deals/europe/feed/',
     'pending', FALSE, 1800, 'Candidate only; review current terms and republication rights.')
ON CONFLICT (name) DO NOTHING;
