const { neon } = require("@neondatabase/serverless");
const { gunzipSync } = require("node:zlib");
const { createHash } = require("node:crypto");

const DATASETS = {
  property: "SW-PROPERTY-WORLD-V1",
  business: "SW-BUSINESS-REGISTRY-V1"
};

const TYPES = {
  property: {
    dataset: "property", collection: "properties", id: "property_id", title: ["display_name", "property_name", "name", "property_id"],
    fields: ["property_id","address_id","bp02_parcel_id","bp02_address_id","source_candidate_parcel_id","source_district_id","source_neighbourhood_id","primary_use","site_state","canonical_status","building_ids"],
    search: ["property_id","bp02_parcel_id","source_candidate_parcel_id","primary_use","source_district_id","source_neighbourhood_id"]
  },
  address: {
    dataset: "property", collection: "addresses", id: "address_id", title: ["address_label","display_name","address_id"],
    fields: ["address_id","bp02_address_id","bp02_parcel_id","property_id","address_label","street_number","street_name","road_id","postcode","district_id","district_name","neighbourhood_id","neighbourhood_name","building_ids","address_type","source_ref"],
    search: ["address_id","bp02_address_id","address_label","street_name","postcode","district_name","neighbourhood_name"]
  },
  building: {
    dataset: "property", collection: "buildings", id: "building_id", title: ["building_name","display_name","name","building_id"],
    fields: ["building_id","property_id","address_id","building_number","building_form","building_use","building_configuration","storeys_above","construction_year","building_condition","premises_ids","access_point_ids"],
    search: ["building_id","property_id","building_number","building_form","building_use","building_condition"]
  },
  premises: {
    dataset: "property", collection: "premises", id: "premises_id", title: ["display_name","premises_name","name","premises_id"],
    fields: ["premises_id","property_id","building_id","address_id","floor_name","primary_function","unit_ids"],
    search: ["premises_id","property_id","building_id","floor_name","primary_function"]
  },
  unit: {
    dataset: "property", collection: "units", id: "unit_id", title: ["unit_locator","display_name","unit_name","unit_id"],
    fields: ["unit_id","property_id","building_id","premises_id","address_id","unit_locator","unit_class","primary_use","occupancy_state","operator_business_id"],
    search: ["unit_id","property_id","building_id","premises_id","unit_locator","unit_class","primary_use","operator_business_id"]
  },
  access_point: {
    dataset: "property", collection: "access_points", id: "access_point_id", title: ["access_point_id"],
    fields: ["access_point_id","bp02_access_point_id","bp02_locator_status","bp02_coordinate_reference","point_m","effective_from_tick","effective_to_tick","canonical_status","point_status","property_id","building_id","premises_id","unit_id","access_type","access_modes"],
    search: ["access_point_id","bp02_access_point_id","property_id","building_id","premises_id","unit_id","access_type","access_modes"]
  },
  business: {
    dataset: "business", collection: "businesses", id: "business_id", title: ["registered_name","trading_name","business_id"],
    fields: ["business_id","registered_name","trading_name","sector","primary_activity","legal_form","business_size","employee_band","status","parent_business_id","primary_establishment_id","registered_address_id"],
    search: ["business_id","registered_name","trading_name","sector","primary_activity"]
  },
  establishment: {
    dataset: "business", collection: "establishments", id: "establishment_id", title: ["establishment_name","display_name","establishment_id"],
    fields: ["establishment_id","business_id","establishment_name","establishment_type","property_id","building_id","premises_id","unit_id","address_id","district_id","neighbourhood_id","floor_level","unit_locator","operating_status","customer_access","delivery_access"],
    search: ["establishment_id","business_id","establishment_name","property_id","building_id","premises_id","unit_id","address_id","district_id","neighbourhood_id","operating_status"]
  }
};

function normalise(value) {
  return String(value ?? "").normalize("NFKD").replace(/[\u0300-\u036f]/g, "")
    .toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
}

function archiveBytes(value) {
  if (Buffer.isBuffer(value) || value instanceof Uint8Array) return Buffer.from(value);
  if (typeof value === "string" && value.startsWith("\\x")) return Buffer.from(value.slice(2), "hex");
  if (typeof value === "string") return Buffer.from(value, "base64");
  throw new Error("Unsupported archive payload encoding");
}

function decodeDataset(row, expectedId) {
  const bytes = archiveBytes(row.compressed_payload);
  const digest = createHash("sha256").update(bytes).digest("hex");
  if (digest !== String(row.source_sha256).trim()) throw new Error("BP04 source archive checksum mismatch");
  const doc = JSON.parse(gunzipSync(bytes).toString("utf8"));
  if (doc?.metadata?.dataset_id !== expectedId || doc?.storage_format !== "textual_json_columnar_v1" || !doc.tables) {
    throw new Error("BP04 source archive identity or format mismatch");
  }
  return doc;
}

function collectionRows(doc, name) {
  const table = doc.tables[name];
  if (!table || !Array.isArray(table.columns) || !Array.isArray(table.rows)) throw new Error("Required BP04 source collection is missing");
  return table.rows.map((values, index) => {
    if (!Array.isArray(values) || values.length !== table.columns.length) throw new Error("Malformed BP04 source row " + name + "[" + index + "]");
    return Object.fromEntries(table.columns.map((column, i) => [column, values[i]]));
  });
}

function buildIndex(documents, sourceHashes) {
  const records = {};
  for (const [type, spec] of Object.entries(TYPES)) {
    const doc = documents[spec.dataset];
    const rows = collectionRows(doc, spec.collection);
    const seen = new Set();
    records[type] = rows.map(source => {
      const id = source[spec.id];
      if (typeof id !== "string" || !id.trim() || seen.has(id)) throw new Error("Missing or duplicate BP04 identity in " + spec.collection);
      seen.add(id);
      const detail = Object.fromEntries(spec.fields.filter(field => Object.hasOwn(source, field)).map(field => [field, source[field]]));
      const title = spec.title.map(field => source[field]).find(value => value !== undefined && value !== null && String(value).trim()) ?? id;
      const haystack = normalise([id, title, ...spec.search.map(field => source[field])].flat().join(" "));
      return { id, record_type: type, title: String(title), detail, haystack, source_dataset: doc.metadata.dataset_id, source_sha256: sourceHashes[spec.dataset] };
    });
  }
  return records;
}

function buildPostings(records) {
  const postings = {};
  for (const [type, rows] of Object.entries(records)) {
    const index = new Map();
    for (const row of rows) {
      const grams = new Set();
      for (let i = 0; i < row.haystack.length - 1; i++) grams.add(row.haystack.slice(i, i + 2));
      for (const gram of grams) {
        if (!index.has(gram)) index.set(gram, new Set());
        index.get(gram).add(row.id);
      }
    }
    postings[type] = index;
  }
  return postings;
}

async function loadIndex(sql) {
  const datasetIds = Object.values(DATASETS);
  const rows = await sql.query(
    `SELECT DISTINCT ON (a.dataset_id) a.dataset_id, a.source_sha256, a.compressed_payload
       FROM sw_property.source_dataset_archive a
       JOIN sw_property.import_dataset d ON d.source_sha256 = a.source_sha256 AND d.dataset_id = a.dataset_id
       JOIN sw_property.import_release r ON r.release_id = d.release_id
      WHERE a.dataset_id = ANY($1::text[])
      ORDER BY a.dataset_id, r.imported_at DESC`,
    [datasetIds]
  );
  const datasetById = new Map(rows.map(row => [row.dataset_id, row]));
  const documents = {}, hashes = {};
  for (const [key, datasetId] of Object.entries(DATASETS)) {
    const row = datasetById.get(datasetId);
    if (!row) throw new Error("BP04 archive not yet available: " + datasetId);
    documents[key] = decodeDataset(row, datasetId);
    hashes[key] = String(row.source_sha256).trim();
  }
  const records = buildIndex(documents, hashes);
  const byId = Object.fromEntries(Object.entries(records).map(([type, rows]) => [type, new Map(rows.map(row => [row.id, row]))]));
  return { records, byId, postings: buildPostings(records), builtAt: new Date().toISOString() };
}

async function getIndex(sql) {
  if (!globalThis.__saltwaterBp04SearchIndex) {
    globalThis.__saltwaterBp04SearchIndex = loadIndex(sql).catch(error => {
      globalThis.__saltwaterBp04SearchIndex = null;
      throw error;
    });
  }
  return globalThis.__saltwaterBp04SearchIndex;
}

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "private, no-store, max-age=0");
  res.setHeader("Vary", "Cookie, Authorization");
  res.setHeader("X-Content-Type-Options", "nosniff");
  if (req.method !== "GET") {
    res.setHeader("Allow", "GET");
    return res.status(405).json({ error: "Method not allowed" });
  }
  if (process.env.SALTWATER_BP04_SEARCH_ENABLED !== "true") {
    return res.status(503).json({ error: "BP04 record search is not enabled until its verified source release is installed." });
  }
  const q = typeof req.query.q === "string" ? req.query.q.trim() : "";
  const type = typeof req.query.type === "string" ? req.query.type : "all";
  const limit = Number.parseInt(req.query.limit || "25", 10);
  const offset = Number.parseInt(req.query.offset || "0", 10);
  if (q.length < 2 || q.length > 120) return res.status(400).json({ error: "Enter a search term between 2 and 120 characters." });
  if (type !== "all" && !Object.hasOwn(TYPES, type)) return res.status(400).json({ error: "Unsupported BP04 record type." });
  if (!Number.isInteger(limit) || limit < 1 || limit > 50 || !Number.isInteger(offset) || offset < 0 || offset > 5000) {
    return res.status(400).json({ error: "Invalid pagination values." });
  }
  const url = process.env.SALTWATER_DATABASE_URL;
  if (!url) return res.status(503).json({ error: "The record service is not configured." });
  try {
    const index = await getIndex(neon(url));
    const needle = normalise(q);
    const types = type === "all" ? Object.keys(TYPES) : [type];
    const matches = [];
    for (const recordType of types) {
      const grams = [...new Set(Array.from({ length: Math.max(0, needle.length - 1) }, (_, i) => needle.slice(i, i + 2)))];
      const postings = index.postings[recordType];
      if (!grams.length || grams.some(gram => !postings.has(gram))) continue;
      const sets = grams.map(gram => postings.get(gram));
      const candidates = new Set([...sets[0]].filter(id => sets.every(set => set.has(id))));
      for (const id of candidates) {
        const row = index.byId[recordType].get(id);
        if (row && row.haystack.includes(needle)) {
          matches.push({ id: row.id, record_type: row.record_type, title: row.title, detail: row.detail, source_dataset: row.source_dataset, source_sha256: row.source_sha256 });
        }
      }
    }
    matches.sort((a, b) => a.record_type.localeCompare(b.record_type) || a.title.localeCompare(b.title) || a.id.localeCompare(b.id));
    return res.status(200).json({
      source: "Saltwater BP04 verified source archives",
      coverage: "BP04 property-world and business-registry core collections; other BP04 collections are not yet indexed",
      query: q, type, total: matches.length, limit, offset,
      built_at: index.builtAt,
      records: matches.slice(offset, offset + limit)
    });
  } catch (error) {
    console.error("Saltwater BP04 search failed", error && error.message ? error.message : "unknown error");
    return res.status(503).json({ error: "BP04 records are not available from the verified production archive yet." });
  }
};

module.exports.__test = { normalise, decodeDataset, collectionRows, buildIndex, buildPostings };
