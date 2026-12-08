-- Deliberately leaves test universe CLOSED to new foundations (development).
-- Run manually after fresh installation. Review before changing state to open.
BEGIN;
INSERT INTO nova.universes(slug,name) VALUES('alpha-privada','Nova Prime · Alpha privada');
SELECT nova.seed_universe(id) FROM nova.universes WHERE slug='alpha-privada';
COMMIT;
