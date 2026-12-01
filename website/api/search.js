const { neon } = require("@neondatabase/serverless");

const TYPES = new Set([
  "all", "district", "neighbourhood", "road", "road_segment", "parcel",
  "address", "feature", "junction", "access_point", "bridge_connector",
  "route", "route_node", "route_segment"
]);

const RECORD_SQL = `
WITH records AS (
  SELECT source_id AS id, 'district'::text AS record_type, name AS title, name AS district, record AS detail FROM sw_geo.bp02_district
  UNION ALL
  SELECT source_id, 'neighbourhood', name, district_source_id, record FROM sw_geo.bp02_neighbourhood
  UNION ALL
  SELECT source_id, 'road', name, ''::text, record FROM sw_geo.bp02_road
  UNION ALL
  SELECT source_id, 'road_segment', source_id, '', record FROM sw_geo.bp02_segment
  UNION ALL
  SELECT source_id, 'parcel', source_id, record->>'district_id', record FROM sw_geo.bp02_parcel
  UNION ALL
  SELECT source_id, 'address', COALESCE(record->'source_address_attributes'->>'address_label', source_id), record->>'district_id', record FROM sw_geo.bp02_address
  UNION ALL
  SELECT source_id, 'feature', name, COALESCE(properties->>'district_id',''), jsonb_build_object('entity_type',entity_type,'properties',properties,'geometry',geometry) FROM sw_geo.bp02_feature
  UNION ALL
  SELECT source_id, 'junction', source_id, '', record FROM sw_geo.bp02_node
  UNION ALL
  SELECT source_id, 'access_point', COALESCE(record->>'display_name',source_id), COALESCE(record->>'district_id',''), record FROM sw_geo.bp02_access_point
  UNION ALL
  SELECT source_id, 'bridge_connector', source_id, '', record FROM sw_geo.bp02_bridge_connector
  UNION ALL
  SELECT source_id, 'route', name, '', record FROM sw_geo.bp02_route
  UNION ALL
  SELECT route_source_id || ':' || sequence_no::text, 'route_node', route_source_id || ' · node ' || sequence_no::text, '', jsonb_build_object('route_id',route_source_id,'sequence',sequence_no,'node_id',node_source_id) FROM sw_geo.bp02_route_node
  UNION ALL
  SELECT route_source_id || ':' || sequence_no::text, 'route_segment', route_source_id || ' · segment ' || sequence_no::text, '', jsonb_build_object('route_id',route_source_id,'sequence',sequence_no,'segment_id',segment_source_id) FROM sw_geo.bp02_route_segment
),
filtered AS (
  SELECT * FROM records
  WHERE ($2 = 'all' OR record_type = $2)
    AND concat_ws(' ', id, title, district, detail::text) ILIKE $1
)
SELECT
  (SELECT count(*)::int FROM filtered) AS total,
  COALESCE((
    SELECT json_agg(row_to_json(page_rows))
    FROM (
      SELECT id, record_type, title, district, detail
      FROM filtered
      ORDER BY record_type, title, id
      LIMIT $3 OFFSET $4
    ) AS page_rows
  ), '[]'::json) AS records;
`;

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "private, no-store, max-age=0");
  res.setHeader("Vary", "Cookie, Authorization");
  res.setHeader("X-Content-Type-Options", "nosniff");

  if (req.method !== "GET") {
    res.setHeader("Allow", "GET");
    return res.status(405).json({ error: "Method not allowed" });
  }

  const q = typeof req.query.q === "string" ? req.query.q.trim() : "";
  const type = typeof req.query.type === "string" ? req.query.type : "all";
  const limitRaw = Number.parseInt(req.query.limit || "25", 10);
  const offsetRaw = Number.parseInt(req.query.offset || "0", 10);

  if (q.length < 2 || q.length > 120) {
    return res.status(400).json({ error: "Enter a search term between 2 and 120 characters." });
  }
  if (!TYPES.has(type)) {
    return res.status(400).json({ error: "Unsupported record type." });
  }
  if (!Number.isInteger(limitRaw) || limitRaw < 1 || limitRaw > 50 ||
      !Number.isInteger(offsetRaw) || offsetRaw < 0 || offsetRaw > 5000) {
    return res.status(400).json({ error: "Invalid pagination values." });
  }

  const databaseUrl = process.env.SALTWATER_DATABASE_URL;
  if (!databaseUrl) {
    return res.status(503).json({ error: "The record service is not configured." });
  }

  try {
    const sql = neon(databaseUrl);
    const result = await sql.query(RECORD_SQL, [`%${q.replace(/[\\%_]/g, "\\$&")}%`, type, limitRaw, offsetRaw]);
    const row = result[0] || { total: 0, records: [] };
    return res.status(200).json({
      source: "Saltwater authoritative BP02 geography register",
      coverage: "BP02 geography only; other blueprint domains are not yet connected",
      query: q,
      type,
      total: row.total,
      limit: limitRaw,
      offset: offsetRaw,
      records: row.records
    });
  } catch (error) {
    console.error("Saltwater record search failed", error && error.message ? error.message : "unknown error");
    return res.status(500).json({ error: "The record search could not be completed." });
  }
};
