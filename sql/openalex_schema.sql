BEGIN;

CREATE TABLE IF NOT EXISTS works (
  id_openalex TEXT PRIMARY KEY,
  doi TEXT,
  titulo TEXT NOT NULL,
  ano_publicacao INTEGER,
  journal TEXT,
  resumo TEXT,
  fetched_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS authors (
  author_id_openalex TEXT PRIMARY KEY,
  nome TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS institutions (
  institution_id_openalex TEXT PRIMARY KEY,
  nome TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS descriptors (
  descriptor_id_openalex TEXT PRIMARY KEY,
  nome TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS keywords (
  keyword TEXT PRIMARY KEY,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS work_authors (
  id_openalex TEXT NOT NULL REFERENCES works(id_openalex) ON DELETE CASCADE,
  author_id_openalex TEXT NOT NULL REFERENCES authors(author_id_openalex) ON DELETE CASCADE,
  author_position INTEGER,
  is_corresponding BOOLEAN,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (id_openalex, author_id_openalex)
);

CREATE TABLE IF NOT EXISTS author_institutions (
  id_openalex TEXT NOT NULL REFERENCES works(id_openalex) ON DELETE CASCADE,
  author_id_openalex TEXT NOT NULL REFERENCES authors(author_id_openalex) ON DELETE CASCADE,
  institution_id_openalex TEXT NOT NULL REFERENCES institutions(institution_id_openalex) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (id_openalex, author_id_openalex, institution_id_openalex)
);

CREATE TABLE IF NOT EXISTS work_descriptors (
  id_openalex TEXT NOT NULL REFERENCES works(id_openalex) ON DELETE CASCADE,
  descriptor_id_openalex TEXT NOT NULL REFERENCES descriptors(descriptor_id_openalex) ON DELETE CASCADE,
  score NUMERIC(6,5),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (id_openalex, descriptor_id_openalex)
);

CREATE TABLE IF NOT EXISTS work_keywords (
  id_openalex TEXT NOT NULL REFERENCES works(id_openalex) ON DELETE CASCADE,
  keyword TEXT NOT NULL REFERENCES keywords(keyword) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (id_openalex, keyword)
);

CREATE INDEX IF NOT EXISTS idx_works_ano_publicacao ON works (ano_publicacao);
CREATE INDEX IF NOT EXISTS idx_works_doi ON works (doi);
CREATE INDEX IF NOT EXISTS idx_work_authors_author_id ON work_authors (author_id_openalex);
CREATE INDEX IF NOT EXISTS idx_author_institutions_institution_id ON author_institutions (institution_id_openalex);
CREATE INDEX IF NOT EXISTS idx_work_descriptors_descriptor_id ON work_descriptors (descriptor_id_openalex);

COMMIT;
