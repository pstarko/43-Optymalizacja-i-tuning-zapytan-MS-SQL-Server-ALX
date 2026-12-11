-- =====================================================================
-- kurier_start.sql – dane startowe do warsztatu
-- "Optymalizacja SQL Server 2025 w praktyce"
--
-- Uruchomienie (przed warsztatem): otwórz w SSMS i naciśnij F5
-- albo:  sqlcmd -S localhost -E -C -i kurier_start.sql
--
-- Skrypt jest powtarzalny: usuwa bazę Kurier i tworzy ją od nowa.
-- UWAGA: przywraca też trzy ustawienia instancji do wartości domyślnych
-- (cost threshold for parallelism = 5, max degree of parallelism = 0,
-- optimize for ad hoc workloads = 0). Uruchamiaj wyłącznie na
-- instancji laboratoryjnej.
-- baza zajmuje około 1 GB.
-- =====================================================================
SET NOCOUNT ON;
USE master;
GO
IF DB_ID(N'Kurier') IS NOT NULL
BEGIN
    ALTER DATABASE Kurier SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Kurier;
END;
GO
CREATE DATABASE Kurier COLLATE Polish_100_CI_AS;
GO
ALTER DATABASE Kurier MODIFY FILE (NAME = N'Kurier', SIZE = 1024MB, FILEGROWTH = 256MB);
ALTER DATABASE Kurier MODIFY FILE (NAME = N'Kurier_log', SIZE = 512MB, FILEGROWTH = 256MB);
ALTER DATABASE Kurier SET RECOVERY SIMPLE;
-- GENERATE_SERIES wymaga poziomu zgodności 160+, dlatego dane ładujemy na 170
ALTER DATABASE Kurier SET COMPATIBILITY_LEVEL = 170;
ALTER DATABASE Kurier SET QUERY_STORE = ON
    (OPERATION_MODE = READ_WRITE, QUERY_CAPTURE_MODE = ALL,
     DATA_FLUSH_INTERVAL_SECONDS = 60, INTERVAL_LENGTH_MINUTES = 15);
GO
-- Ustawienia instancji w stanie "po instalacji"
EXEC sp_configure 'show advanced options', 1;  RECONFIGURE;
EXEC sp_configure 'cost threshold for parallelism', 5;  RECONFIGURE;
EXEC sp_configure 'max degree of parallelism', 0;       RECONFIGURE;
EXEC sp_configure 'optimize for ad hoc workloads', 0;   RECONFIGURE;
GO
USE Kurier;
GO
CREATE SCHEMA logistyka;
GO
-- ---------------------------------------------------------------------
-- 1. Oddziały (16) – jeden w każdym województwie
-- ---------------------------------------------------------------------
CREATE TABLE logistyka.oddzialy (
    oddzial_id   tinyint      NOT NULL CONSTRAINT PK_oddzialy PRIMARY KEY,
    miasto       nvarchar(40) NOT NULL,
    wojewodztwo  nvarchar(40) NOT NULL
);
INSERT INTO logistyka.oddzialy (oddzial_id, miasto, wojewodztwo) VALUES
 (1, N'Warszawa', N'mazowieckie'),        (2, N'Kraków', N'małopolskie'),
 (3, N'Wrocław', N'dolnośląskie'),        (4, N'Poznań', N'wielkopolskie'),
 (5, N'Gdańsk', N'pomorskie'),            (6, N'Łódź', N'łódzkie'),
 (7, N'Katowice', N'śląskie'),            (8, N'Lublin', N'lubelskie'),
 (9, N'Szczecin', N'zachodniopomorskie'), (10, N'Bydgoszcz', N'kujawsko-pomorskie'),
 (11, N'Białystok', N'podlaskie'),        (12, N'Rzeszów', N'podkarpackie'),
 (13, N'Kielce', N'świętokrzyskie'),      (14, N'Olsztyn', N'warmińsko-mazurskie'),
 (15, N'Opole', N'opolskie'),             (16, N'Zielona Góra', N'lubuskie');

-- ---------------------------------------------------------------------
-- 2. Kurierzy (640 = 40 na oddział)
-- ---------------------------------------------------------------------
CREATE TABLE logistyka.kurierzy (
    kurier_id   int          NOT NULL CONSTRAINT PK_kurierzy PRIMARY KEY,
    imie        nvarchar(30) NOT NULL,
    nazwisko    nvarchar(40) NOT NULL,
    oddzial_id  tinyint      NOT NULL
        CONSTRAINT FK_kurierzy_oddzialy REFERENCES logistyka.oddzialy (oddzial_id)
);
INSERT INTO logistyka.kurierzy (kurier_id, imie, nazwisko, oddzial_id)
SELECT g.value,
       CHOOSE(1 + g.value % 10, N'Adam', N'Bartosz', N'Damian', N'Grzegorz', N'Kamil',
              N'Łukasz', N'Michał', N'Paweł', N'Rafał', N'Wojciech'),
       CHOOSE(1 + (g.value / 10) % 12, N'Nowak', N'Wójcik', N'Lewandowski', N'Zieliński',
              N'Szymański', N'Woźniak', N'Dąbrowski', N'Kozłowski', N'Jankowski',
              N'Mazur', N'Kwiatkowski', N'Krawczyk'),
       1 + (g.value - 1) / 40
FROM GENERATE_SERIES(1, 640) AS g;

-- ---------------------------------------------------------------------
-- 3. Nadawcy (20 000). Nadawca 1 to platforma MegaMarket – nadaje
--    co czwartą przesyłkę. Nadawcy 2–21 to średnie sklepy, reszta to
--    małe firmy i osoby prywatne.
-- ---------------------------------------------------------------------
CREATE TABLE logistyka.nadawcy (
    nadawca_id  int           NOT NULL CONSTRAINT PK_nadawcy PRIMARY KEY,
    nazwa       nvarchar(100) NOT NULL,
    nip         char(10)      NULL,
    typ         varchar(10)   NOT NULL,   -- 'PLATFORMA', 'SKLEP', 'FIRMA', 'PRYWATNY'
    oddzial_id  tinyint       NOT NULL
        CONSTRAINT FK_nadawcy_oddzialy REFERENCES logistyka.oddzialy (oddzial_id),
    data_umowy  date          NOT NULL
);
INSERT INTO logistyka.nadawcy (nadawca_id, nazwa, nip, typ, oddzial_id, data_umowy)
SELECT g.value,
       CASE WHEN g.value = 1  THEN N'MegaMarket sp. z o.o.'
            WHEN g.value <= 21 THEN N'Sklep internetowy ' +
                 CHOOSE(1 + g.value % 5, N'Moda', N'Dom', N'Sport', N'Zabawki', N'Książki')
                 + N' ' + CAST(g.value AS nvarchar(10))
            WHEN g.value % 3 = 0 THEN N'Firma handlowa ' + CAST(g.value AS nvarchar(10))
            ELSE N'Klient prywatny ' + CAST(g.value AS nvarchar(10)) END,
       CASE WHEN g.value <= 21 OR g.value % 3 = 0
            THEN CAST(5200000000 + CAST(g.value AS bigint) * 7919 % 99999999 AS char(10)) END,
       CASE WHEN g.value = 1 THEN 'PLATFORMA' WHEN g.value <= 21 THEN 'SKLEP'
            WHEN g.value % 3 = 0 THEN 'FIRMA' ELSE 'PRYWATNY' END,
       1 + g.value % 16,
       DATEADD(DAY, (g.value * 37) % 700, '2023-01-01')
FROM GENERATE_SERIES(1, 20000) AS g;
GO
-- ---------------------------------------------------------------------
-- 4. Przesyłki (2 000 000). Tabela przyszła z hurtowni jako STERTA
--    bez klucza i bez indeksów – tak ma zostać do Modułu 2.
--    Okres: 2025-01-01 – 2026-12-09, dane deterministyczne.
-- ---------------------------------------------------------------------
CREATE TABLE logistyka.przesylki (
    przesylka_id         int           NOT NULL,
    numer_listu          varchar(20)   NOT NULL,
    nadawca_id           int           NOT NULL,
    oddzial_nadania_id   tinyint       NOT NULL,
    oddzial_docelowy_id  tinyint       NOT NULL,
    kurier_id            int           NULL,
    data_nadania         datetime2(0)  NOT NULL,
    data_doreczenia      datetime2(0)  NULL,
    status               varchar(20)   NOT NULL,
    waga_kg              decimal(6,2)  NOT NULL,
    oplata               decimal(8,2)  NOT NULL,
    kwota_pobrania       decimal(10,2) NULL,
    odbiorca_kod         char(6)       NOT NULL,
    uwagi                nvarchar(300) NULL
);
GO
WITH s AS (
    SELECT g.value AS n,
           CAST(g.value AS bigint) * 2654435761 % 4294967291 AS h1,
           CAST(g.value AS bigint) * 40503 % 65521            AS h2
    FROM GENERATE_SERIES(1, 2000000) AS g
), d AS (
    SELECT n, h1, h2,
           CASE WHEN n % 100 < 25 THEN 1                         -- MegaMarket: 25%
                WHEN n % 100 < 40 THEN 2 + (h1 % 20)             -- 20 sklepów: po 0,75%
                WHEN n % 400 = 399 THEN 15001 + (n / 400) % 5000 -- okazjonalni: po 1
                ELSE 22 + (h1 % 14979) END                       -- reszta: po ok. 80
               AS nadawca_id,
           DATEADD(SECOND, (CAST(n AS bigint) - 1) * 153 / 5 + h2 % 30,
                   CAST('2025-01-01T06:00:00' AS datetime2(0))) AS data_nadania,
           CAST(1 + h2 % 16 AS tinyint)          AS oddzial_docelowy_id
    FROM s
)
INSERT INTO logistyka.przesylki WITH (TABLOCK)
      (przesylka_id, numer_listu, nadawca_id, oddzial_nadania_id, oddzial_docelowy_id,
       kurier_id, data_nadania, data_doreczenia, status, waga_kg, oplata,
       kwota_pobrania, odbiorca_kod, uwagi)
SELECT d.n,
       'PL' + RIGHT('000000000' + CAST(CAST(d.n AS bigint) * 7368787 % 10000000000 AS varchar(12)), 10),
       d.nadawca_id,
       CAST(1 + d.nadawca_id % 16 AS tinyint),
       d.oddzial_docelowy_id,
       (d.oddzial_docelowy_id - 1) * 40 + 1 + d.h1 % 40,
       d.data_nadania,
       CASE WHEN d.data_nadania >= '2026-12-07' THEN NULL
            WHEN d.h1 % 1000 < 10 THEN NULL
            ELSE DATEADD(MINUTE, 600 + d.h1 % 2400, d.data_nadania) END,
       CASE WHEN d.data_nadania >= '2026-12-08 12:00:00' THEN 'W_SORTOWNI'
            WHEN d.data_nadania >= '2026-12-07' THEN 'W_DORECZENIU'
            WHEN d.h1 % 1000 < 2  THEN 'AWARIA'
            WHEN d.h1 % 1000 < 10 THEN 'ZWROT'
            ELSE 'DORECZONA' END,
       CAST(0.1 + (d.h2 % 2990) / 100.0 AS decimal(6,2)),
       CAST(12.99 + (d.h2 % 2990) / 100.0 * 0.8 AS decimal(8,2)),
       CASE WHEN d.h1 % 10 < 3 THEN CAST(20 + d.h1 % 98000 / 100.0 AS decimal(10,2)) END,
       RIGHT('0' + CAST(d.h1 % 100 AS varchar(2)), 2) + '-' +
           RIGHT('00' + CAST(d.h2 % 1000 AS varchar(3)), 3),
       NULL
FROM d;
GO
-- Uwagi dopisane później przez biuro obsługi klienta (co 8. przesyłka).
-- Na stercie wydłużone wiersze nie mieszczą się na swoich stronach
-- i zostają przeniesione (forwarded records) – to celowe.
UPDATE logistyka.przesylki
SET uwagi = N'Klient prosi o kontakt telefoniczny przed doręczeniem. '
          + N'Paczkę można zostawić u sąsiada spod numeru ' + CAST(przesylka_id % 90 + 1 AS nvarchar(3))
          + N'. Brama od podwórza, domofon nie działa.'
WHERE przesylka_id % 8 = 0;
GO
-- ---------------------------------------------------------------------
-- 5. Statystyki i kontrola
-- ---------------------------------------------------------------------
UPDATE STATISTICS logistyka.nadawcy WITH FULLSCAN;
UPDATE STATISTICS logistyka.kurierzy WITH FULLSCAN;
GO
-- Scenariusz: baza przeniesiona z SQL Server 2017 bez podniesienia
-- poziomu zgodności. Tak zostaje aż do Modułu 6.
ALTER DATABASE Kurier SET COMPATIBILITY_LEVEL = 140;
ALTER DATABASE Kurier SET QUERY_STORE CLEAR;
DBCC FREEPROCCACHE WITH NO_INFOMSGS;
GO
SELECT t.name AS tabela, SUM(p.rows) AS wierszy
FROM sys.tables AS t
JOIN sys.partitions AS p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE SCHEMA_NAME(t.schema_id) = 'logistyka'
GROUP BY t.name
ORDER BY wierszy;
GO
