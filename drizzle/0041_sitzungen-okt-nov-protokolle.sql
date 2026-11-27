-- Protokolle der Sitzungen 26.10.2026 und 27.11.2026 ins HQ-Ressort «Sitzungen»,
-- dazu die nächste Sitzung 18.01.2027.
--
-- Hintergrund: 0033 hat den 26.10. übersprungen, weil es an dem Datum schon eine
-- (leere) Sitzung gab, und 0035 befüllt nur importierte Sitzungen. Darum füllt
-- diese Migration bestehende Sitzungen auf, statt sie zu überspringen:
--   * Sitzung am Datum wird gefunden oder angelegt.
--   * Leitung/Protokollführung/Protokoll nur, wenn noch leer.
--   * Traktandum mit gleichem Titel: Notizen nur, wenn noch leer. Sonst neu.
--   * Pendenzen (Todos) nur, wenn es an der Sitzung noch keine mit gleichem Titel gibt.
-- Inhalte, die in der App schon erfasst sind, werden nicht überschrieben
-- (nur die Reihenfolge der gleichnamigen Traktanden wird gesetzt).

CREATE OR REPLACE FUNCTION pg_temp.j_sitzung(rid integer, d text, zeit text) RETURNS integer AS $f$
DECLARE sid integer;
BEGIN
  SELECT id INTO sid FROM sitzungen WHERE "ressortId" = rid AND datum = d ORDER BY id LIMIT 1;
  IF sid IS NULL THEN
    INSERT INTO sitzungen ("ressortId", datum, startzeit, ort, protokoll)
    VALUES (rid, d, zeit, '', '') RETURNING id INTO sid;
  ELSIF zeit <> '' THEN
    UPDATE sitzungen SET startzeit = zeit WHERE id = sid AND startzeit = '';
  END IF;
  RETURN sid;
END $f$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION pg_temp.j_kopf(sid integer, leitung text, prot text, notiz text, wer text[]) RETURNS void AS $f$
BEGIN
  UPDATE sitzungen SET sitzungsleitung = leitung WHERE id = sid AND sitzungsleitung = '';
  UPDATE sitzungen SET protokollfuehrung = prot WHERE id = sid AND protokollfuehrung = '';
  IF notiz <> '' THEN
    UPDATE sitzungen SET protokoll = notiz WHERE id = sid AND protokoll = '';
  END IF;
  INSERT INTO sitzung_anwesende ("sitzungId", "userId")
    SELECT sid, id FROM users WHERE name = ANY (wer) ON CONFLICT DO NOTHING;
END $f$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION pg_temp.j_traktandum(sid integer, titel text, notiz text, pos integer, fertig boolean, autor integer) RETURNS integer AS $f$
DECLARE tid integer;
BEGIN
  SELECT id INTO tid FROM traktanden WHERE "sitzungId" = sid AND text = titel ORDER BY id LIMIT 1;
  IF tid IS NULL THEN
    INSERT INTO traktanden ("sitzungId", text, notizen, reihenfolge, erledigt, "erstelltVon")
    VALUES (sid, titel, notiz, pos, fertig, autor) RETURNING id INTO tid;
  ELSE
    UPDATE traktanden SET notizen = notiz WHERE id = tid AND notizen = '' AND notiz <> '';
    UPDATE traktanden SET reihenfolge = pos WHERE id = tid;
    IF fertig THEN
      UPDATE traktanden SET erledigt = true WHERE id = tid;
    END IF;
  END IF;
  RETURN tid;
END $f$ LANGUAGE plpgsql;

-- erledigt_notiz NULL = offen, sonst erledigt per Sitzung 27.11.2026.
CREATE OR REPLACE FUNCTION pg_temp.j_todo(rid integer, sid integer, tid integer, t text, beschr text, frist text, wer text[], erledigt_notiz text, autor integer) RETURNS void AS $f$
DECLARE neu integer;
BEGIN
  IF EXISTS (SELECT 1 FROM todos WHERE "sitzungId" = sid AND titel = t) THEN
    RETURN;
  END IF;
  INSERT INTO todos ("ressortId", "sitzungId", "traktandumId", titel, beschreibung, "fristDatum", status, "erledigtAm", "erledigtNotiz", "erstelltVon")
  VALUES (
    rid, sid, tid, t, beschr, frist,
    CASE WHEN erledigt_notiz IS NULL THEN 'offen' ELSE 'erledigt' END,
    CASE WHEN erledigt_notiz IS NULL THEN NULL ELSE timestamptz '2026-11-27 21:00:00+01' END,
    COALESCE(erledigt_notiz, ''), autor
  ) RETURNING id INTO neu;
  INSERT INTO todo_assignees ("todoId", "userId") SELECT neu, id FROM users WHERE name = ANY (wer);
END $f$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION pg_temp.j_booking(t text, notiz text, link text, von text) RETURNS void AS $f$
BEGIN
  INSERT INTO booking_anfragen ("ressortId", titel, notiz, link, "erstelltVon")
  SELECT b.id, t, notiz, link, (SELECT id FROM users WHERE name = von LIMIT 1)
  FROM ressorts b
  WHERE b."anlassId" IS NULL AND b."hatBooking" = true
    AND NOT EXISTS (SELECT 1 FROM booking_anfragen a WHERE a."ressortId" = b.id AND a.titel = t)
  ORDER BY b.id
  LIMIT 1;
END $f$ LANGUAGE plpgsql;
--> statement-breakpoint

DO $do$
DECLARE
  rid integer;
  sid integer;
  autor integer;
  t_pend integer;
  t_varia integer;
  t_suisa integer;
  t_next integer;
BEGIN
  SELECT id INTO rid FROM ressorts WHERE "anlassId" IS NULL AND "hatSitzungen" = true ORDER BY id LIMIT 1;
  IF rid IS NULL THEN
    RETURN;
  END IF;
  SELECT id INTO autor FROM users WHERE name = 'Ambar' LIMIT 1;

  -- ── Sitzung 26.10.2026 ────────────────────────────────────────────────
  sid := pg_temp.j_sitzung(rid, '2026-10-26', '');
  PERFORM pg_temp.j_kopf(sid, 'Ambar', 'Ambar',
    'Originalprotokoll: https://docs.google.com/document/d/1d1J18_YtSyvRNqDy3Kv6rBNjetzcUEknggjr9Es8Ps0/edit',
    ARRAY['Ambar', 'Dällen', 'Laurin', 'Päde', 'Lucien', 'Nina', 'Mike']);

  PERFORM pg_temp.j_traktandum(sid, 'Befindlichkeitsrunde', '', 1, true, autor);
  t_pend := pg_temp.j_traktandum(sid, 'Pendenzen aus der letzten Sitzung', $t$• Suisa: Nina macht weiter, bis es eingegroovt ist.
• Info-Mail-Eingang: Dällen betreut ihn jetzt mit Jarvis (KI-Assistenz).
• Präsidium: Bank-Infos wechseln und weiteres anpassen, Dällen schaut mit Simä und Yves.
• GV: für dieses Jahr gemacht.
• Haus-Felsenau-Bewohnende: Einlass, wenn sie zahlen können. Dällen schreibt Fabienne zurück. Dazu nach einer Nummer fragen (Nachtwache o. ä.), über die wir das Heim bei Problemen erreichen, und was «es geht nicht» (siehe Mail) für uns bedeuten könnte, evtl. auch mit wem es nicht funktioniert.
• To-do-Liste Putzen/Vorbereitung: Ambar macht die Liste, Dällen den Abschnitt pro Anlass in der App.
• Licht-Einführung: Yves für Laurin, am 31.10. zusammen.$t$, 2, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Einblick für Lucien und Päde', $t$Rahmen
• Etwa 1 Sitzung pro Monat, optimal 1 Retraite mit GV pro Jahr (lange nicht mehr geschafft).
• Etwa alle zwei Wochen ein Anlass.
• Sommerpause meist Juli bis September, ideal für Retraite und/oder Putzaktion.

Ressorts und Aufgaben
• Bedarf: Deko, Social Media/Werbung, Technik.
• Hilfe bei allen kleinen Vor- und Nachbereitungen: allgemeine To-do-Liste in der App zum Abhaken.
• Schichten machen.

Organisation: Orga-App und Spinnplan.

Wo mitmachen, wie viel Kapazität?
• Lucien: motiviert für Deko und Technik, vor allem Licht (Interesse, noch ohne Erfahrung), je nachdem Social Media.
• Päde: motiviert, aber nicht riesige Kapazität. Social Media, kleinere To-dos, Deko mit Lucien.$t$, 3, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Rückblick: TÔ YÔ und Kinderparty', $t$• 09.10. TÔ YÔ (Japan)
• 24.10. Kinderparty «Beats für Gross und Klein»$t$, 4, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Nächste Anlässe: Infos und Verantwortungen', $t$• 30.10. Reservation Pluto
• 31.10. Daydance QUM: AV Dällen, BV Ambar. Da: Laurin, Mike, Nina, Lucien, Päde. Mike kocht Daal mit Naan (20 Personen). Licht: Laurin mit Yves.
• 06.11. Jugendsession: AV Dällen, BV Ambar. Mike wahrscheinlich nicht da, Laurin (Licht), Nina, Päde. Essen: evtl. zusammen Pizza bestellen.
• 07.11. Kitchen: AV Nina, BV Ambar, Filmen Dällen. Laurin unsicher, Mike, Yves (Licht)? Mike kocht. Die Band will am Nachmittag früh aufstellen und vor dem Soundcheck nochmals Pause machen (direkt mit Bäscht).
• 14.11. Artlu Bubble: AV Dällen, BV Ambar. Da: Lucien, Päde (evtl. später), Nina, Laurin, Mike. Kochen: evtl. Lucien, sonst wen organisieren.
• 28.11. Soirée Tropicale
• 12.12. Mothers Cake und Fancy and the Boys
• Anfrage Sturzflug Drum&Bass: im Herbst kaum noch Termine, lieber Soirée Tropicale. Sturzflug eher Winter/Frühling oder Herbst 2027.$t$, 5, true, autor);
  t_varia := pg_temp.j_traktandum(sid, 'Varia: Booking-Vorschlag Tortoise', $t$• Booking-Vorschlag von Nina: Tortoise (Dällen schaut).
• Nächste Sitzung: 27.11., 20:30 Uhr, kurz sitzen und dann vorbereiten.$t$, 6, true, autor);

  -- Pendenzen 26.10., Stand nach der Sitzung vom 27.11.
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'Suisa weiterführen, bis es eingegroovt ist', '', NULL,
    ARRAY['Nina'], 'Sitzung 27.11.: Nina hat das Suisa-Konto aktiviert.', autor);
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'Präsidium: Bank-Infos wechseln und weiteres anpassen', 'Zusammen mit Simä und Yves.', NULL,
    ARRAY['Dällen'], 'Sitzung 27.11.: Bank-Infos übernimmt Ambar mit Simä (neue Pendenz).', autor);
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'Haus Felsenau: Fabienne zurückschreiben',
    'Einlass, wenn sie zahlen können. Nach einer Notfallnummer (Nachtwache) fragen und klären, was «es geht nicht» für uns bedeutet und mit wem es nicht funktioniert.', NULL,
    ARRAY['Dällen'], 'Sitzung 27.11.: Nachtwache-Nummer kommt aufs Schild beim Einlass (neue Pendenz).', autor);
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'To-do-Liste für Putzen und Vorbereitung erstellen', '', NULL,
    ARRAY['Ambar'], NULL, autor);
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'Abschnitt Putzen/Vorbereitung pro Anlass in der App einrichten', 'Für Ambars To-do-Liste.', NULL,
    ARRAY['Dällen'], 'Standard-Checkliste pro Anlass (Vorbereitung und Nachbereitung) ist in der App.', autor);
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'Licht-Einführung von Yves für Laurin', 'Am 31.10. zusammen anschauen.', '2026-10-31',
    ARRAY['Laurin', 'Yves'], NULL, autor);
  PERFORM pg_temp.j_todo(rid, sid, t_varia, 'Booking-Vorschlag Tortoise anschauen', 'Vorschlag von Nina.', NULL,
    ARRAY['Dällen'], 'Sitzung 27.11.: 2027 nur Festival-Touren (Mai, Ende August). Melden sich, wenn sie eine Club-Tour planen.', autor);

  -- ── Sitzung 27.11.2026 ────────────────────────────────────────────────
  sid := pg_temp.j_sitzung(rid, '2026-11-27', '20:30');
  PERFORM pg_temp.j_kopf(sid, 'Ambar', 'Ambar', '',
    ARRAY['Ambar', 'Dällen', 'Laurin', 'Lucien', 'Nina']);

  PERFORM pg_temp.j_traktandum(sid, 'Befindlichkeitsrunde', '', 1, true, autor);
  t_pend := pg_temp.j_traktandum(sid, 'Pendenzen aus der letzten Sitzung', $t$• Präsidium: Bank-Infos wechseln, Ambar schaut mit Simä.
• Haus-Felsenau-Bewohnende: Dällen macht ein Schild für den Einlass mit der Nachtwache-Nummer vom Haus Felsenau.
• Booking-Vorschlag Tortoise (Dällen): 2027 sind Festival-Touren im Mai oder Ende August geplant. Sie melden sich wieder, wenn sie eine Club-Tour planen.$t$, 2, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Social Media für die neue Saison', $t$• Frage an Päde: Social Media für die neue Saison an Ambar übergeben? (offen)$t$, 3, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Anfrage Album Release Party «the sentis»', $t$• Anfrage aus dem Quartier, via Nina: https://mx3.ch/p/12060J
• Nina meint, live klingen sie nicht so gut wie auf dem Demo. Evtl. mal als Vorband, keine Prio.$t$, 4, true, autor);
  t_suisa := pg_temp.j_traktandum(sid, 'Suisa', $t$Konzerte
• Nina hat das Konto aktiviert. Setlisten sind nicht mehr nötig, ohne Setliste gilt aber die Pauschale. Setlisten machen ist darum wahrscheinlich besser für uns.
• Ausgaben für Künstler:innen (Essen, Übernachtung) in der Abrechnung eintragen. Miete Club 500.– pro Veranstaltung passt.

DJ-Anlässe
• Bisher im Vertrag: pauschal 5 DJ-Anlässe pro Jahr, 10/15.– Eintritt, 100 Personen pro Anlass, Bier 4.50. Wird im Voraus bezahlt und Ende Jahr korrigiert.
• Neu: 6 DJ-Anlässe pro Jahr, 10/15.– Eintritt, 80 Personen pro Anlass, Bier 6.–.

Private Anlässe: Nina klärt noch, wie das läuft.$t$, 5, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Rückblick', $t$• 31.10. Daydance QUM
• 06.11. Jugendsession
• 07.11. Kitchen
• 14.11. Artlu Bubble$t$, 6, true, autor);
  t_next := pg_temp.j_traktandum(sid, 'Nächste Anlässe: Infos und Verantwortungen', $t$• 28.11. Soirée Tropicale: AV Mike, BV Ambar. Auch dabei: Lucien, Ambar, Dällen, Nina evtl., Mike, Laurin, Yves evtl. Kochen: Julio, Essen 19:30. Acts kommen ca. 19:00. Start 21:00.
• 12.12. Mothers Cake und Fancy and the Boys: AV Dällen, BV Ambar/Mike? Auch dabei: Lucien ab 21:30, Nina, Dällen, Laurin wahrscheinlich nicht. Kochen: Lucien sucht wen. Ton: Bäscht. Licht: Yves. Ankunft Bands offen. Start 21:00.$t$, 7, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Nächste Saison Frühling 2027', $t$• 06.02. Herzkern
• 13.02. Nemoralis
• 20.03. Rauschen
• Anfrage Sturzflug Drum&Bass, evtl. März: Sturzflug wäre im Frühling interessiert. Dällen überlegt sich ein Datum.
• 10. bis 25.04. Frühlingsferien
• Anfrage Fulu Theater: Proben im Club vom 6. bis 15. Mai. Evtl. können sie etwas bezahlen (je nach Crowdfunding), sonst wieder ein Deal wie beim Hausfest, allenfalls Gratiseintritte fürs Theater o. ä.
• 11.06. Super Jet Kinoko
• Evtl. Acid Rooster, Juni
• Evtl. Mystery Lights, Juli$t$, 8, true, autor);
  PERFORM pg_temp.j_traktandum(sid, 'Varia', $t$• Nächste Sitzung: 18. Januar 2027, 20:30 Uhr.$t$, 9, true, autor);
  UPDATE traktanden SET reihenfolge = 10, erledigt = true WHERE "sitzungId" = sid AND text = 'Danach gemeinsam vorbereiten';

  -- Pendenzen 27.11.
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'Präsidium: Bank-Infos wechseln', 'Zusammen mit Simä.', NULL,
    ARRAY['Ambar'], NULL, autor);
  PERFORM pg_temp.j_todo(rid, sid, t_pend, 'Schild für den Einlass mit Nachtwache-Nummer vom Haus Felsenau', '', NULL,
    ARRAY['Dällen'], NULL, autor);
  PERFORM pg_temp.j_todo(rid, sid, t_suisa, 'Suisa: klären, wie es mit privaten Anlässen ist', '', NULL,
    ARRAY['Nina'], NULL, autor);
  PERFORM pg_temp.j_todo(rid, sid, t_next, 'Kochen am 12.12. (Mothers Cake) organisieren', '', '2026-12-12',
    ARRAY['Lucien'], NULL, autor);
  PERFORM pg_temp.j_todo(rid, sid, t_next, 'Sturzflug Drum&Bass: Datum im Frühling 2027 überlegen', 'Evtl. März.', NULL,
    ARRAY['Dällen'], NULL, autor);

  PERFORM pg_temp.j_booking('Tortoise',
    'Vorschlag von Nina (Sitzung 26.10.2026). 2027 nur Festival-Touren (Mai, Ende August), melden sich bei einer Club-Tour.', '', 'Nina');
  PERFORM pg_temp.j_booking('the sentis',
    'Album Release Party, aus dem Quartier (Sitzung 27.11.2026). Live schwächer als Demo, evtl. Vorband, keine Prio.', 'https://mx3.ch/p/12060J', 'Nina');
  PERFORM pg_temp.j_booking('Sturzflug Drum&Bass',
    'Interessiert im Frühling 2027, evtl. März. Dällen überlegt sich ein Datum (Sitzung 27.11.2026).', '', 'Dällen');

  -- ── Nächste Sitzung 18.01.2027 ────────────────────────────────────────
  IF NOT EXISTS (SELECT 1 FROM sitzungen WHERE "ressortId" = rid AND datum = '2027-01-18') THEN
    sid := pg_temp.j_sitzung(rid, '2027-01-18', '20:30');
    PERFORM pg_temp.j_traktandum(sid, 'Befindlichkeitsrunde', '', 1, false, autor);
    PERFORM pg_temp.j_traktandum(sid, 'Pendenzen aus der letzten Sitzung', '', 2, false, autor);
    PERFORM pg_temp.j_traktandum(sid, 'Rückblick', '', 3, false, autor);
    PERFORM pg_temp.j_traktandum(sid, 'Nächste Anlässe: Infos und Verantwortungen', '', 4, false, autor);
    PERFORM pg_temp.j_traktandum(sid, 'Varia', '', 5, false, autor);
  END IF;
END
$do$;
