-- Run after schema.sql and onboarding-role.sql. Read-only, RLS-preserving projection.
BEGIN;
CREATE FUNCTION nova.project_economy(p_planet bigint,p_as_of timestamptz)
RETURNS TABLE(metal numeric,crystal numeric,hydrogen numeric,
 metal_per_hour numeric,crystal_per_hour numeric,hydrogen_per_hour numeric,
 energy_generated numeric,energy_demand numeric,efficiency numeric,storage_capacity numeric,
 calculated_at timestamptz)
LANGUAGE sql STABLE STRICT SECURITY INVOKER SET search_path=pg_catalog AS $$
 WITH levels AS (
   SELECT a.metal,a.crystal,a.hydrogen,a.calculated_at,e.race_id,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='metal'),0)::numeric AS m,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='cristal'),0)::numeric AS c,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='hidrogeno'),0)::numeric AS h,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='solar'),0)::numeric AS solar
   FROM nova.economy a JOIN nova.planets p ON p.id=a.planet_id
   JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id
   LEFT JOIN nova.buildings b ON b.planet_id=p.id
   WHERE a.planet_id=p_planet
   GROUP BY a.planet_id,a.metal,a.crystal,a.hydrogen,a.calculated_at,e.race_id
 ), power AS (
   SELECT *,100*solar AS generated,
     20*(m+c+h)*CASE race_id WHEN 'veyrathi' THEN 1.10 WHEN 'kharzul' THEN .95 WHEN 'nexari' THEN 1.25 ELSE 1 END AS demand,
     CASE race_id WHEN 'aster' THEN 1.10 WHEN 'nexari' THEN 1.15 ELSE 1 END AS bonus,
     greatest(0,extract(epoch FROM (p_as_of-calculated_at)))/3600 AS hours
   FROM levels
 ), factors AS (
   SELECT *,CASE WHEN demand=0 THEN 1::numeric ELSE least(1,generated/demand) END AS eff FROM power
 ), rates AS (
   SELECT *,120*m*bonus*eff AS rm,80*c*bonus*eff AS rc,40*h*bonus*eff AS rh FROM factors
 )
 SELECT round(least(greatest(100000::numeric,metal),metal+rm*hours),6),
        round(least(greatest(100000::numeric,crystal),crystal+rc*hours),6),
        round(least(greatest(100000::numeric,hydrogen),hydrogen+rh*hours),6),
        round(rm,6),round(rc,6),round(rh,6),generated,demand,round(eff,6),
        100000::numeric,greatest(calculated_at,p_as_of)
 FROM rates
$$;
REVOKE EXECUTE ON FUNCTION nova.project_economy(bigint,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.project_economy(bigint,timestamptz) TO nova_onboarding;
COMMIT;
