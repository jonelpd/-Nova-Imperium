-- Alpha 0.9.6 · Vista de flotas (alerta de ataque entrante, como en OGame).
-- El defensor puede ver los ataques en vuelo dirigidos a sus planetas. La API solo expone
-- hora de llegada, coordenadas, número total de naves y si es intento de conquista;
-- nunca la identidad del atacante ni la composición de la flota.
DO $$BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_policy WHERE polrelid='nova.attacks'::regclass AND polname='attacks_defender_view') THEN
  CREATE POLICY attacks_defender_view ON nova.attacks FOR SELECT TO nova_onboarding
   USING (phase='outbound' AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=attacks.defender_id AND e.universe_id=attacks.universe_id));
 END IF;
END$$;
