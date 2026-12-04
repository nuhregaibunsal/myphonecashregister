USE master;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'DESKTOP-230C94K\User')
  CREATE LOGIN [DESKTOP-230C94K\User] FROM WINDOWS WITH DEFAULT_DATABASE = UNSALDB;
GO
USE UNSALDB;
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE sid = SUSER_SID(N'DESKTOP-230C94K\User'))
  CREATE USER fiyatgor_okuyucu FOR LOGIN [DESKTOP-230C94K\User];
DECLARE @u sysname = (SELECT name FROM sys.database_principals WHERE sid = SUSER_SID(N'DESKTOP-230C94K\User'));
EXEC (N'GRANT SELECT ON dbo.F0101TBLSTOKLAR TO ' + N'[' + @u + N']');
EXEC (N'GRANT SELECT ON dbo.F0101TBLBIRIMLEREX TO ' + N'[' + @u + N']');
EXEC (N'GRANT SELECT ON dbo.TBLFASTERSTOKLAR TO ' + N'[' + @u + N']');
EXEC (N'GRANT UPDATE (SATISFIYATI1, ESKIFIYAT1, FIYATDEGISMETARIHI1) ON dbo.F0101TBLBIRIMLEREX TO ' + N'[' + @u + N']');
EXEC (N'GRANT SELECT ON dbo.F0101TBLKDVGRUPLARI TO ' + N'[' + @u + N']');
EXEC (N'GRANT SELECT ON dbo.TBLBIRIMTAN TO ' + N'[' + @u + N']');
EXEC (N'GRANT SELECT ON dbo.TBLFIYATTAN TO ' + N'[' + @u + N']');
EXEC (N'GRANT INSERT ON dbo.F0101TBLSTOKLAR TO ' + N'[' + @u + N']');
EXEC (N'GRANT INSERT ON dbo.F0101TBLBIRIMLEREX TO ' + N'[' + @u + N']');
EXEC (N'GRANT UPDATE (ANABIRIM, BIRIMEX) ON dbo.F0101TBLSTOKLAR TO ' + N'[' + @u + N']');
EXEC (N'GRANT SELECT, INSERT ON dbo.F0101TBLSTOKKODTAN TO ' + N'[' + @u + N']');
EXEC (N'GRANT UPDATE (KOD1, KOD2, KOD3, KOD4, KOD5, KOD6, KOD7, KOD9, KOD10) ON dbo.F0101TBLSTOKLAR TO ' + N'[' + @u + N']');
EXEC (N'GRANT UPDATE (MALINCINSI) ON dbo.F0101TBLSTOKLAR TO ' + N'[' + @u + N']');
DECLARE @t sysname;
DECLARE donemler CURSOR LOCAL FAST_FORWARD FOR
  SELECT name FROM sys.tables
  WHERE name LIKE 'F0101D[0-9][0-9][0-9][0-9]TBLDEVGIRBASLIK' OR name LIKE 'F0101D[0-9][0-9][0-9][0-9]TBLDEVGIRHAREKET'
     OR name LIKE 'F0101D[0-9][0-9][0-9][0-9]TBLSTOKHAREKETLERI' OR name LIKE 'F0101D[0-9][0-9][0-9][0-9]TBLDEPOENVANTER';
OPEN donemler;
FETCH NEXT FROM donemler INTO @t;
WHILE @@FETCH_STATUS = 0
BEGIN
  EXEC (N'GRANT SELECT, INSERT ON dbo.' + @t + N' TO [' + @u + N']');
  FETCH NEXT FROM donemler INTO @t;
END;
CLOSE donemler; DEALLOCATE donemler;
IF NOT EXISTS (SELECT 1 FROM sys.database_role_members rm JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id WHERE r.name = N'db_backupoperator' AND rm.member_principal_id = USER_ID(@u))
  EXEC sp_addrolemember N'db_backupoperator', @u;
SELECT N'Tamam: ' + @u + N' urunleri okuyabilir, fiyat degistirebilir, yeni urun, ozel kod ve stok girisi (devir giris fisi) ekleyebilir ve veritabani yedegi (COPY_ONLY) alabilir. Silme ve baska degisiklik izni yok.' AS Sonuc;
