/* =====================================================================
   ExamenDB.sql  -  Examen Final Programación 2
   Plataforma de exámenes en capas (ASP.NET WebForms + C# + SQL Server)

   - Se ejecuta de principio a fin en un servidor limpio (SQL Server 2016 SP1 o superior).
   - Se puede volver a ejecutar sin errores (usa IF NOT EXISTS / CREATE OR ALTER).
   - Cadena de conexión sugerida para Web.config:
       Data Source=.\SQLEXPRESS;Initial Catalog=ExamenDB;Integrated Security=True

   Usuarios de prueba (cambiar las claves antes de entregar a producción):
       admin@examen.local        /  Admin2026!        (rol Administrador)
       estudiante@examen.local   /  Estudiante2026!   (rol Estudiante)

   Esquema de claves (lo debe usar la capa de Lógica al validar el login):
       PBKDF2-HMAC-SHA1, sal aleatoria, 100000 iteraciones, 32 bytes de hash.
       C#:  new Rfc2898DeriveBytes(clave, salt, iteraciones).GetBytes(32)
   ===================================================================== */
SET NOCOUNT ON;
GO

IF DB_ID(N'ExamenDB') IS NULL
    CREATE DATABASE ExamenDB;
GO

USE ExamenDB;
GO

/* ---------------------------------------------------------------------
   1. TABLAS
   --------------------------------------------------------------------- */

-- Roles del sistema (Administrador, Estudiante)
IF OBJECT_ID(N'dbo.Rol', N'U') IS NULL
CREATE TABLE dbo.Rol (
    IdRol   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Rol PRIMARY KEY,
    Nombre  NVARCHAR(50)      NOT NULL CONSTRAINT UQ_Rol_Nombre UNIQUE
);
GO

-- Tipo de persona (Estudiante, Docente, Administrativo)
IF OBJECT_ID(N'dbo.Tipo', N'U') IS NULL
CREATE TABLE dbo.Tipo (
    IdTipo  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Tipo PRIMARY KEY,
    Nombre  NVARCHAR(50)      NOT NULL CONSTRAINT UQ_Tipo_Nombre UNIQUE
);
GO

-- Datos personales (quién es). Una persona puede existir sin usuario.
IF OBJECT_ID(N'dbo.Persona', N'U') IS NULL
CREATE TABLE dbo.Persona (
    IdPersona      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Persona PRIMARY KEY,
    Identificacion NVARCHAR(20)      NOT NULL CONSTRAINT UQ_Persona_Identificacion UNIQUE,
    Nombre         NVARCHAR(80)      NOT NULL,
    Apellidos      NVARCHAR(120)     NOT NULL,
    Telefono       NVARCHAR(20)      NULL,
    IdTipo         INT               NOT NULL,
    CONSTRAINT FK_Persona_Tipo FOREIGN KEY (IdTipo) REFERENCES dbo.Tipo(IdTipo)
);
GO

-- Credenciales de acceso (cómo entra). Se separa de Persona: una es identidad, la otra es acceso.
IF OBJECT_ID(N'dbo.Usuario', N'U') IS NULL
CREATE TABLE dbo.Usuario (
    IdUsuario     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Usuario PRIMARY KEY,
    IdPersona     INT               NOT NULL CONSTRAINT UQ_Usuario_Persona UNIQUE,   -- 1 persona = 1 usuario
    IdRol         INT               NOT NULL,
    Correo        NVARCHAR(150)     NOT NULL CONSTRAINT UQ_Usuario_Correo UNIQUE,    -- correo único
    ClaveHash     VARBINARY(64)     NOT NULL,                                        -- nunca texto plano
    ClaveSalt     VARBINARY(32)     NOT NULL,
    Iteraciones   INT               NOT NULL CONSTRAINT DF_Usuario_Iter DEFAULT (100000),
    Activo        BIT               NOT NULL CONSTRAINT DF_Usuario_Activo DEFAULT (1),
    FechaCreacion DATETIME2(0)      NOT NULL CONSTRAINT DF_Usuario_Fecha DEFAULT (SYSDATETIME()),
    CONSTRAINT FK_Usuario_Persona FOREIGN KEY (IdPersona) REFERENCES dbo.Persona(IdPersona),
    CONSTRAINT FK_Usuario_Rol     FOREIGN KEY (IdRol)     REFERENCES dbo.Rol(IdRol)
);
GO

-- Banco de preguntas
IF OBJECT_ID(N'dbo.Pregunta', N'U') IS NULL
CREATE TABLE dbo.Pregunta (
    IdPregunta    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Pregunta PRIMARY KEY,
    Enunciado     NVARCHAR(500)     NOT NULL,
    Dificultad    VARCHAR(10)       NOT NULL CONSTRAINT DF_Pregunta_Dificultad DEFAULT ('Facil'),
    Activa        BIT               NOT NULL CONSTRAINT DF_Pregunta_Activa DEFAULT (1),
    FechaCreacion DATETIME2(0)      NOT NULL CONSTRAINT DF_Pregunta_Fecha DEFAULT (SYSDATETIME()),
    CONSTRAINT CK_Pregunta_Dificultad CHECK (Dificultad IN ('Facil','Dificil'))
);
GO

-- Opciones de cada pregunta: cantidad variable (mínimo 2 lo valida el procedimiento)
IF OBJECT_ID(N'dbo.Respuesta', N'U') IS NULL
CREATE TABLE dbo.Respuesta (
    IdRespuesta INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Respuesta PRIMARY KEY,
    IdPregunta  INT               NOT NULL,
    Descripcion NVARCHAR(300)     NOT NULL,
    EsCorrecta  BIT               NOT NULL CONSTRAINT DF_Respuesta_Correcta DEFAULT (0),
    CONSTRAINT FK_Respuesta_Pregunta FOREIGN KEY (IdPregunta) REFERENCES dbo.Pregunta(IdPregunta),
    -- Permite que IntentoDetalle garantice que la opción elegida pertenece a esa pregunta
    CONSTRAINT UQ_Respuesta_Id_Pregunta UNIQUE (IdRespuesta, IdPregunta)
);
GO

-- Regla "una sola respuesta correcta por pregunta" garantizada por la propia BD
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_Respuesta_UnaCorrecta' AND object_id = OBJECT_ID(N'dbo.Respuesta'))
    CREATE UNIQUE INDEX UX_Respuesta_UnaCorrecta ON dbo.Respuesta(IdPregunta) WHERE EsCorrecta = 1;
GO

-- Un intento de examen (quién, cuándo, cuánto sacó)
IF OBJECT_ID(N'dbo.Intento', N'U') IS NULL
CREATE TABLE dbo.Intento (
    IdIntento      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Intento PRIMARY KEY,
    IdUsuario      INT               NOT NULL,
    FechaInicio    DATETIME2(0)      NOT NULL CONSTRAINT DF_Intento_Inicio DEFAULT (SYSDATETIME()),
    FechaFin       DATETIME2(0)      NULL,
    Estado         VARCHAR(12)       NOT NULL CONSTRAINT DF_Intento_Estado DEFAULT ('EnCurso'),
    TotalPreguntas INT               NOT NULL CONSTRAINT DF_Intento_Total DEFAULT (0),
    Aciertos       INT               NULL,
    Nota           DECIMAL(5,2)      NULL,
    Aprobado       BIT               NULL,
    CONSTRAINT FK_Intento_Usuario FOREIGN KEY (IdUsuario) REFERENCES dbo.Usuario(IdUsuario),
    CONSTRAINT CK_Intento_Estado  CHECK (Estado IN ('EnCurso','Finalizado')),
    CONSTRAINT CK_Intento_Nota    CHECK (Nota IS NULL OR Nota BETWEEN 0 AND 100),
    CONSTRAINT CK_Intento_Aciertos CHECK (Aciertos IS NULL OR Aciertos BETWEEN 0 AND TotalPreguntas),
    -- Un intento finalizado siempre tiene nota, fecha de fin y resultado; uno en curso no
    CONSTRAINT CK_Intento_Coherente CHECK (
        (Estado = 'EnCurso'    AND Nota IS NULL AND FechaFin IS NULL AND Aciertos IS NULL AND Aprobado IS NULL)
     OR (Estado = 'Finalizado' AND Nota IS NOT NULL AND FechaFin IS NOT NULL AND Aciertos IS NOT NULL AND Aprobado IS NOT NULL))
);
GO

-- Cada usuario solo puede tener un intento "EnCurso" a la vez
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_Intento_UnoEnCurso' AND object_id = OBJECT_ID(N'dbo.Intento'))
    CREATE UNIQUE INDEX UX_Intento_UnoEnCurso ON dbo.Intento(IdUsuario) WHERE Estado = 'EnCurso';
GO

-- Detalle del intento: las preguntas asignadas y lo que respondió en cada una.
-- EsCorrecta es una "foto" del momento de responder: si luego el admin edita la pregunta, el historial no cambia.
IF OBJECT_ID(N'dbo.IntentoDetalle', N'U') IS NULL
CREATE TABLE dbo.IntentoDetalle (
    IdIntento      INT          NOT NULL,
    IdPregunta     INT          NOT NULL,
    Orden          INT          NOT NULL,
    IdRespuesta    INT          NULL,          -- NULL = aún sin responder
    EsCorrecta     BIT          NULL,
    FechaRespuesta DATETIME2(0) NULL,
    CONSTRAINT PK_IntentoDetalle PRIMARY KEY (IdIntento, IdPregunta),    -- repetir un clic sobrescribe, no suma
    CONSTRAINT UQ_IntentoDetalle_Orden UNIQUE (IdIntento, Orden),
    CONSTRAINT FK_IntentoDetalle_Intento  FOREIGN KEY (IdIntento)  REFERENCES dbo.Intento(IdIntento),
    CONSTRAINT FK_IntentoDetalle_Pregunta FOREIGN KEY (IdPregunta) REFERENCES dbo.Pregunta(IdPregunta),
    -- FK compuesta: la opción elegida tiene que pertenecer a esa misma pregunta
    CONSTRAINT FK_IntentoDetalle_Respuesta FOREIGN KEY (IdRespuesta, IdPregunta)
        REFERENCES dbo.Respuesta(IdRespuesta, IdPregunta)
);
GO

-- Tipo de tabla para enviar una pregunta con todas sus opciones en una sola llamada (maestro-detalle)
IF TYPE_ID(N'dbo.TipoRespuestaLista') IS NULL
CREATE TYPE dbo.TipoRespuestaLista AS TABLE (
    IdRespuesta INT           NULL,        -- NULL = opción nueva
    Descripcion NVARCHAR(300) NOT NULL,
    EsCorrecta  BIT           NOT NULL
);
GO

-- Función auxiliar: ¿el usuario es administrador?
CREATE OR ALTER FUNCTION dbo.fn_EsAdministrador (@IdUsuario INT)
RETURNS BIT
AS
BEGIN
    RETURN CASE WHEN EXISTS (
        SELECT 1 FROM dbo.Usuario u
        INNER JOIN dbo.Rol r ON r.IdRol = u.IdRol
        WHERE u.IdUsuario = @IdUsuario AND u.Activo = 1 AND r.Nombre = N'Administrador')
        THEN 1 ELSE 0 END;
END
GO

/* ---------------------------------------------------------------------
   2. PROCEDIMIENTOS ALMACENADOS
   Convención: usp_<Entidad>_<Acción>. No se usa el prefijo sp_ (reservado para el sistema).
   Errores de negocio: THROW con número >= 50000 (SqlException.Number) y mensaje en español,
   para que la capa de Lógica los pueda mostrar tal cual.
   --------------------------------------------------------------------- */

-- ---------- Rol ----------
CREATE OR ALTER PROCEDURE dbo.usp_Rol_Listar
AS
BEGIN
    SET NOCOUNT ON;
    SELECT IdRol, Nombre FROM dbo.Rol ORDER BY Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Rol_ObtenerPorId
    @IdRol INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT IdRol, Nombre FROM dbo.Rol WHERE IdRol = @IdRol;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Rol_Insertar
    @Nombre NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET @Nombre = LTRIM(RTRIM(ISNULL(@Nombre, N'')));
    IF @Nombre = N'' THROW 50001, N'El nombre es obligatorio.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Rol WHERE Nombre = @Nombre) THROW 50002, N'Ya existe un registro con ese nombre.', 1;

    INSERT INTO dbo.Rol (Nombre) VALUES (@Nombre);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS IdRol;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Rol_Actualizar
    @IdRol INT,
    @Nombre NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET @Nombre = LTRIM(RTRIM(ISNULL(@Nombre, N'')));
    IF @Nombre = N'' THROW 50001, N'El nombre es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE IdRol = @IdRol) THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Rol WHERE Nombre = @Nombre AND IdRol <> @IdRol) THROW 50002, N'Ya existe un registro con ese nombre.', 1;

    UPDATE dbo.Rol SET Nombre = @Nombre WHERE IdRol = @IdRol;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Rol_Eliminar
    @IdRol INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE IdRol = @IdRol) THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE IdRol = @IdRol)
        THROW 50004, N'No se puede eliminar: está en uso por uno o más usuarios.', 1;

    DELETE FROM dbo.Rol WHERE IdRol = @IdRol;
END
GO

-- ---------- Tipo ----------
CREATE OR ALTER PROCEDURE dbo.usp_Tipo_Listar
AS
BEGIN
    SET NOCOUNT ON;
    SELECT IdTipo, Nombre FROM dbo.Tipo ORDER BY Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Tipo_ObtenerPorId
    @IdTipo INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT IdTipo, Nombre FROM dbo.Tipo WHERE IdTipo = @IdTipo;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Tipo_Insertar
    @Nombre NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET @Nombre = LTRIM(RTRIM(ISNULL(@Nombre, N'')));
    IF @Nombre = N'' THROW 50001, N'El nombre es obligatorio.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Tipo WHERE Nombre = @Nombre) THROW 50002, N'Ya existe un registro con ese nombre.', 1;

    INSERT INTO dbo.Tipo (Nombre) VALUES (@Nombre);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS IdTipo;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Tipo_Actualizar
    @IdTipo INT,
    @Nombre NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET @Nombre = LTRIM(RTRIM(ISNULL(@Nombre, N'')));
    IF @Nombre = N'' THROW 50001, N'El nombre es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Tipo WHERE IdTipo = @IdTipo) THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Tipo WHERE Nombre = @Nombre AND IdTipo <> @IdTipo) THROW 50002, N'Ya existe un registro con ese nombre.', 1;

    UPDATE dbo.Tipo SET Nombre = @Nombre WHERE IdTipo = @IdTipo;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Tipo_Eliminar
    @IdTipo INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Tipo WHERE IdTipo = @IdTipo) THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Persona WHERE IdTipo = @IdTipo)
        THROW 50004, N'No se puede eliminar: está en uso por una o más personas.', 1;

    DELETE FROM dbo.Tipo WHERE IdTipo = @IdTipo;
END
GO

-- ---------- Persona ----------
CREATE OR ALTER PROCEDURE dbo.usp_Persona_Listar
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.IdPersona, p.Identificacion, p.Nombre, p.Apellidos, p.Telefono, p.IdTipo, t.Nombre AS Tipo
    FROM dbo.Persona p
    INNER JOIN dbo.Tipo t ON t.IdTipo = p.IdTipo
    ORDER BY p.Apellidos, p.Nombre;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Persona_ObtenerPorId
    @IdPersona INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.IdPersona, p.Identificacion, p.Nombre, p.Apellidos, p.Telefono, p.IdTipo, t.Nombre AS Tipo
    FROM dbo.Persona p
    INNER JOIN dbo.Tipo t ON t.IdTipo = p.IdTipo
    WHERE p.IdPersona = @IdPersona;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Persona_Insertar
    @Identificacion NVARCHAR(20),
    @Nombre         NVARCHAR(80),
    @Apellidos      NVARCHAR(120),
    @Telefono       NVARCHAR(20) = NULL,
    @IdTipo         INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Identificacion = LTRIM(RTRIM(ISNULL(@Identificacion, N'')));
    SET @Nombre         = LTRIM(RTRIM(ISNULL(@Nombre, N'')));
    SET @Apellidos      = LTRIM(RTRIM(ISNULL(@Apellidos, N'')));
    IF @Identificacion = N'' OR @Nombre = N'' OR @Apellidos = N'' THROW 50001, N'Identificación, nombre y apellidos son obligatorios.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Tipo WHERE IdTipo = @IdTipo) THROW 50005, N'El tipo seleccionado no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Persona WHERE Identificacion = @Identificacion) THROW 50002, N'Ya existe una persona con esa identificación.', 1;

    INSERT INTO dbo.Persona (Identificacion, Nombre, Apellidos, Telefono, IdTipo)
    VALUES (@Identificacion, @Nombre, @Apellidos, NULLIF(LTRIM(RTRIM(@Telefono)), N''), @IdTipo);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS IdPersona;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Persona_Actualizar
    @IdPersona      INT,
    @Identificacion NVARCHAR(20),
    @Nombre         NVARCHAR(80),
    @Apellidos      NVARCHAR(120),
    @Telefono       NVARCHAR(20) = NULL,
    @IdTipo         INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Identificacion = LTRIM(RTRIM(ISNULL(@Identificacion, N'')));
    SET @Nombre         = LTRIM(RTRIM(ISNULL(@Nombre, N'')));
    SET @Apellidos      = LTRIM(RTRIM(ISNULL(@Apellidos, N'')));
    IF @Identificacion = N'' OR @Nombre = N'' OR @Apellidos = N'' THROW 50001, N'Identificación, nombre y apellidos son obligatorios.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Persona WHERE IdPersona = @IdPersona) THROW 50003, N'El registro no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Tipo WHERE IdTipo = @IdTipo) THROW 50005, N'El tipo seleccionado no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Persona WHERE Identificacion = @Identificacion AND IdPersona <> @IdPersona)
        THROW 50002, N'Ya existe una persona con esa identificación.', 1;

    UPDATE dbo.Persona
    SET Identificacion = @Identificacion, Nombre = @Nombre, Apellidos = @Apellidos,
        Telefono = NULLIF(LTRIM(RTRIM(@Telefono)), N''), IdTipo = @IdTipo
    WHERE IdPersona = @IdPersona;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Persona_Eliminar
    @IdPersona INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Persona WHERE IdPersona = @IdPersona) THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE IdPersona = @IdPersona)
        THROW 50004, N'No se puede eliminar: la persona tiene un usuario asociado.', 1;

    DELETE FROM dbo.Persona WHERE IdPersona = @IdPersona;
END
GO

-- ---------- Usuario ----------
-- Devuelve lo necesario para validar el login. La comparación del hash se hace en la capa de Lógica.
-- Solo devuelve usuarios activos; si el correo no existe devuelve 0 filas (la app muestra un mensaje genérico).
CREATE OR ALTER PROCEDURE dbo.usp_Usuario_ObtenerParaLogin
    @Correo NVARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.IdUsuario, u.Correo, u.ClaveHash, u.ClaveSalt, u.Iteraciones,
           u.IdRol, r.Nombre AS Rol,
           p.Nombre + N' ' + p.Apellidos AS NombreCompleto
    FROM dbo.Usuario u
    INNER JOIN dbo.Rol r     ON r.IdRol = u.IdRol
    INNER JOIN dbo.Persona p ON p.IdPersona = u.IdPersona
    WHERE u.Correo = @Correo AND u.Activo = 1;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Usuario_Listar
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.IdUsuario, u.Correo, u.Activo, u.IdRol, r.Nombre AS Rol,
           u.IdPersona, p.Nombre + N' ' + p.Apellidos AS NombreCompleto
    FROM dbo.Usuario u
    INNER JOIN dbo.Rol r     ON r.IdRol = u.IdRol
    INNER JOIN dbo.Persona p ON p.IdPersona = u.IdPersona
    ORDER BY u.Correo;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Usuario_ObtenerPorId
    @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.IdUsuario, u.Correo, u.Activo, u.IdRol, r.Nombre AS Rol,
           u.IdPersona, p.Nombre + N' ' + p.Apellidos AS NombreCompleto
    FROM dbo.Usuario u
    INNER JOIN dbo.Rol r     ON r.IdRol = u.IdRol
    INNER JOIN dbo.Persona p ON p.IdPersona = u.IdPersona
    WHERE u.IdUsuario = @IdUsuario;
END
GO

-- El hash y la sal los calcula la capa de Lógica; la BD nunca ve la clave en texto plano.
CREATE OR ALTER PROCEDURE dbo.usp_Usuario_Insertar
    @IdPersona   INT,
    @IdRol       INT,
    @Correo      NVARCHAR(150),
    @ClaveHash   VARBINARY(64),
    @ClaveSalt   VARBINARY(32),
    @Iteraciones INT = 100000
AS
BEGIN
    SET NOCOUNT ON;
    SET @Correo = LTRIM(RTRIM(ISNULL(@Correo, N'')));
    IF @Correo = N'' OR @ClaveHash IS NULL OR @ClaveSalt IS NULL THROW 50001, N'Correo y clave son obligatorios.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Persona WHERE IdPersona = @IdPersona) THROW 50005, N'La persona seleccionada no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE IdRol = @IdRol) THROW 50005, N'El rol seleccionado no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE IdPersona = @IdPersona) THROW 50002, N'Esa persona ya tiene un usuario.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE Correo = @Correo) THROW 50002, N'Ya existe un usuario con ese correo.', 1;

    INSERT INTO dbo.Usuario (IdPersona, IdRol, Correo, ClaveHash, ClaveSalt, Iteraciones)
    VALUES (@IdPersona, @IdRol, @Correo, @ClaveHash, @ClaveSalt, @Iteraciones);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS IdUsuario;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Usuario_Actualizar
    @IdUsuario INT,
    @IdRol     INT,
    @Correo    NVARCHAR(150),
    @Activo    BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Correo = LTRIM(RTRIM(ISNULL(@Correo, N'')));
    IF @Correo = N'' THROW 50001, N'El correo es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE IdUsuario = @IdUsuario) THROW 50003, N'El registro no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE IdRol = @IdRol) THROW 50005, N'El rol seleccionado no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE Correo = @Correo AND IdUsuario <> @IdUsuario)
        THROW 50002, N'Ya existe un usuario con ese correo.', 1;

    -- No dejar el sistema sin administradores activos
    IF dbo.fn_EsAdministrador(@IdUsuario) = 1
       AND (@Activo = 0 OR NOT EXISTS (SELECT 1 FROM dbo.Rol WHERE IdRol = @IdRol AND Nombre = N'Administrador'))
       AND (SELECT COUNT(*) FROM dbo.Usuario u INNER JOIN dbo.Rol r ON r.IdRol = u.IdRol
            WHERE r.Nombre = N'Administrador' AND u.Activo = 1) <= 1
        THROW 50006, N'No se puede: es el único administrador activo.', 1;

    UPDATE dbo.Usuario SET IdRol = @IdRol, Correo = @Correo, Activo = @Activo WHERE IdUsuario = @IdUsuario;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Usuario_CambiarClave
    @IdUsuario   INT,
    @ClaveHash   VARBINARY(64),
    @ClaveSalt   VARBINARY(32),
    @Iteraciones INT = 100000
AS
BEGIN
    SET NOCOUNT ON;
    IF @ClaveHash IS NULL OR @ClaveSalt IS NULL THROW 50001, N'La clave es obligatoria.', 1;
    UPDATE dbo.Usuario SET ClaveHash = @ClaveHash, ClaveSalt = @ClaveSalt, Iteraciones = @Iteraciones
    WHERE IdUsuario = @IdUsuario;
    IF @@ROWCOUNT = 0 THROW 50003, N'El registro no existe.', 1;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Usuario_Eliminar
    @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE IdUsuario = @IdUsuario) THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Intento WHERE IdUsuario = @IdUsuario)
        THROW 50004, N'No se puede eliminar: el usuario tiene intentos de examen. Desactívelo en su lugar.', 1;
    IF dbo.fn_EsAdministrador(@IdUsuario) = 1
       AND (SELECT COUNT(*) FROM dbo.Usuario u INNER JOIN dbo.Rol r ON r.IdRol = u.IdRol
            WHERE r.Nombre = N'Administrador' AND u.Activo = 1) <= 1
        THROW 50006, N'No se puede: es el único administrador activo.', 1;

    DELETE FROM dbo.Usuario WHERE IdUsuario = @IdUsuario;
END
GO

-- ---------- Pregunta y Respuesta (maestro-detalle) ----------
CREATE OR ALTER PROCEDURE dbo.usp_Pregunta_Listar
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.IdPregunta, p.Enunciado, p.Dificultad, p.Activa,
           (SELECT COUNT(*) FROM dbo.Respuesta r WHERE r.IdPregunta = p.IdPregunta) AS CantidadRespuestas
    FROM dbo.Pregunta p
    ORDER BY p.IdPregunta;
END
GO

-- Dos resultados: 1) la pregunta  2) sus respuestas (con EsCorrecta, solo para administración)
CREATE OR ALTER PROCEDURE dbo.usp_Pregunta_ObtenerPorId
    @IdPregunta INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT IdPregunta, Enunciado, Dificultad, Activa FROM dbo.Pregunta WHERE IdPregunta = @IdPregunta;
    SELECT IdRespuesta, IdPregunta, Descripcion, EsCorrecta
    FROM dbo.Respuesta WHERE IdPregunta = @IdPregunta ORDER BY IdRespuesta;
END
GO

-- Crea (si @IdPregunta es NULL) o edita una pregunta junto con todas sus opciones, en una sola transacción.
CREATE OR ALTER PROCEDURE dbo.usp_Pregunta_Guardar
    @IdPregunta INT = NULL,
    @Enunciado  NVARCHAR(500),
    @Dificultad VARCHAR(10) = 'Facil',      -- 'Facil' o 'Dificil'
    @Activa     BIT = 1,
    @Respuestas dbo.TipoRespuestaLista READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Enunciado = LTRIM(RTRIM(ISNULL(@Enunciado, N'')));
    IF @Enunciado = N'' THROW 50001, N'El enunciado es obligatorio.', 1;
    IF @Dificultad IS NULL OR @Dificultad NOT IN ('Facil','Dificil') THROW 50014, N'La dificultad debe ser Facil o Dificil.', 1;
    IF (SELECT COUNT(*) FROM @Respuestas) < 2 THROW 50010, N'La pregunta necesita al menos 2 respuestas.', 1;
    IF EXISTS (SELECT 1 FROM @Respuestas WHERE LTRIM(RTRIM(Descripcion)) = N'') THROW 50001, N'Ninguna respuesta puede estar vacía.', 1;
    IF (SELECT COUNT(*) FROM @Respuestas WHERE EsCorrecta = 1) <> 1 THROW 50011, N'Debe haber exactamente una respuesta correcta.', 1;
    IF @IdPregunta IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Pregunta WHERE IdPregunta = @IdPregunta)
        THROW 50003, N'La pregunta no existe.', 1;
    IF @IdPregunta IS NOT NULL AND EXISTS (
        SELECT 1 FROM @Respuestas t
        WHERE t.IdRespuesta IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM dbo.Respuesta r WHERE r.IdRespuesta = t.IdRespuesta AND r.IdPregunta = @IdPregunta))
        THROW 50012, N'Una de las respuestas no pertenece a esta pregunta.', 1;

    BEGIN TRY
        BEGIN TRAN;

        IF @IdPregunta IS NULL
        BEGIN
            INSERT INTO dbo.Pregunta (Enunciado, Dificultad, Activa) VALUES (@Enunciado, @Dificultad, @Activa);
            SET @IdPregunta = CAST(SCOPE_IDENTITY() AS INT);
        END
        ELSE
        BEGIN
            UPDATE dbo.Pregunta SET Enunciado = @Enunciado, Dificultad = @Dificultad, Activa = @Activa WHERE IdPregunta = @IdPregunta;

            -- Opciones que el administrador quitó: solo se pueden borrar si nadie las ha elegido
            IF EXISTS (
                SELECT 1 FROM dbo.Respuesta r
                WHERE r.IdPregunta = @IdPregunta
                  AND NOT EXISTS (SELECT 1 FROM @Respuestas t WHERE t.IdRespuesta = r.IdRespuesta)
                  AND EXISTS (SELECT 1 FROM dbo.IntentoDetalle d WHERE d.IdRespuesta = r.IdRespuesta))
                THROW 50013, N'No se puede quitar una respuesta que ya fue elegida en algún intento.', 1;

            DELETE r FROM dbo.Respuesta r
            WHERE r.IdPregunta = @IdPregunta
              AND NOT EXISTS (SELECT 1 FROM @Respuestas t WHERE t.IdRespuesta = r.IdRespuesta);

            -- Se limpian las marcas primero para no chocar con el índice de "una sola correcta"
            UPDATE dbo.Respuesta SET EsCorrecta = 0 WHERE IdPregunta = @IdPregunta;

            UPDATE r SET r.Descripcion = LTRIM(RTRIM(t.Descripcion)), r.EsCorrecta = t.EsCorrecta
            FROM dbo.Respuesta r
            INNER JOIN @Respuestas t ON t.IdRespuesta = r.IdRespuesta
            WHERE r.IdPregunta = @IdPregunta;
        END

        INSERT INTO dbo.Respuesta (IdPregunta, Descripcion, EsCorrecta)
        SELECT @IdPregunta, LTRIM(RTRIM(Descripcion)), EsCorrecta
        FROM @Respuestas WHERE IdRespuesta IS NULL;

        COMMIT TRAN;
        SELECT @IdPregunta AS IdPregunta;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_Pregunta_Eliminar
    @IdPregunta INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Pregunta WHERE IdPregunta = @IdPregunta) THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.IntentoDetalle WHERE IdPregunta = @IdPregunta)
        THROW 50004, N'No se puede eliminar: la pregunta ya forma parte de intentos de examen. Desactívela en su lugar.', 1;

    BEGIN TRAN;
        DELETE FROM dbo.Respuesta WHERE IdPregunta = @IdPregunta;
        DELETE FROM dbo.Pregunta  WHERE IdPregunta = @IdPregunta;
    COMMIT TRAN;
END
GO

-- Respuestas de una pregunta (para la pantalla de administración)
CREATE OR ALTER PROCEDURE dbo.usp_Respuesta_ListarPorPregunta
    @IdPregunta INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT IdRespuesta, IdPregunta, Descripcion, EsCorrecta
    FROM dbo.Respuesta WHERE IdPregunta = @IdPregunta ORDER BY IdRespuesta;
END
GO

-- Eliminar una sola respuesta (el resto de cambios se hace con usp_Pregunta_Guardar)
CREATE OR ALTER PROCEDURE dbo.usp_Respuesta_Eliminar
    @IdRespuesta INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @IdPregunta INT = (SELECT IdPregunta FROM dbo.Respuesta WHERE IdRespuesta = @IdRespuesta);
    IF @IdPregunta IS NULL THROW 50003, N'El registro no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.IntentoDetalle WHERE IdRespuesta = @IdRespuesta)
        THROW 50004, N'No se puede eliminar: la respuesta ya fue elegida en algún intento.', 1;
    IF (SELECT COUNT(*) FROM dbo.Respuesta WHERE IdPregunta = @IdPregunta) <= 2
        THROW 50010, N'La pregunta necesita al menos 2 respuestas.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Respuesta WHERE IdRespuesta = @IdRespuesta AND EsCorrecta = 1)
        THROW 50011, N'No puede eliminar la respuesta correcta; marque otra como correcta primero.', 1;

    DELETE FROM dbo.Respuesta WHERE IdRespuesta = @IdRespuesta;
END
GO

-- ---------- Motor del examen ----------
-- Inicia un intento (o devuelve el que el usuario ya tiene en curso, para no duplicar).
-- @CantidadPreguntas NULL = todas las preguntas activas válidas (las 20); si se indica, se toman al azar.
-- Orden del examen: primero las preguntas fáciles y luego las difíciles; dentro de cada grupo, al azar.
-- Las preguntas quedan fijadas en IntentoDetalle, así dos usuarios nunca comparten estado.
CREATE OR ALTER PROCEDURE dbo.usp_Intento_Iniciar
    @IdUsuario         INT,
    @CantidadPreguntas INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE IdUsuario = @IdUsuario AND Activo = 1)
        THROW 50020, N'Usuario no válido.', 1;
    IF @CantidadPreguntas IS NOT NULL AND @CantidadPreguntas <= 0
        THROW 50021, N'La cantidad de preguntas debe ser mayor que cero.', 1;

    DECLARE @IdIntento INT = (SELECT IdIntento FROM dbo.Intento WHERE IdUsuario = @IdUsuario AND Estado = 'EnCurso');
    IF @IdIntento IS NOT NULL
    BEGIN
        SELECT @IdIntento AS IdIntento, CAST(0 AS BIT) AS EsNuevo;
        RETURN;
    END

    BEGIN TRAN;

        INSERT INTO dbo.Intento (IdUsuario) VALUES (@IdUsuario);
        SET @IdIntento = CAST(SCOPE_IDENTITY() AS INT);

        -- Solo preguntas activas, con al menos 2 opciones y exactamente 1 correcta
        INSERT INTO dbo.IntentoDetalle (IdIntento, IdPregunta, Orden)
        SELECT @IdIntento, s.IdPregunta,
               ROW_NUMBER() OVER (ORDER BY CASE s.Dificultad WHEN 'Facil' THEN 0 ELSE 1 END, s.Azar)
        FROM (
            SELECT TOP (ISNULL(@CantidadPreguntas, 2147483647)) p.IdPregunta, p.Dificultad, NEWID() AS Azar
            FROM dbo.Pregunta p
            WHERE p.Activa = 1
              AND (SELECT COUNT(*) FROM dbo.Respuesta r WHERE r.IdPregunta = p.IdPregunta) >= 2
              AND (SELECT COUNT(*) FROM dbo.Respuesta r WHERE r.IdPregunta = p.IdPregunta AND r.EsCorrecta = 1) = 1
            ORDER BY Azar
        ) s;

        DECLARE @Total INT = (SELECT COUNT(*) FROM dbo.IntentoDetalle WHERE IdIntento = @IdIntento);
        IF @Total = 0 THROW 50022, N'No hay preguntas disponibles para el examen.', 1;

        UPDATE dbo.Intento SET TotalPreguntas = @Total WHERE IdIntento = @IdIntento;

    COMMIT TRAN;

    SELECT @IdIntento AS IdIntento, CAST(1 AS BIT) AS EsNuevo;
END
GO

-- Devuelve la pregunta número @Orden del intento y sus opciones.
-- IMPORTANTE: NO devuelve EsCorrecta; la capa de presentación nunca debe conocer la respuesta correcta.
--   Resultado 1: IdPregunta, Orden, Enunciado, Dificultad, TotalPreguntas, IdRespuestaElegida (NULL si no ha respondido)
--   Resultado 2: IdRespuesta, Descripcion (cantidad variable de filas)
CREATE OR ALTER PROCEDURE dbo.usp_Intento_ObtenerPregunta
    @IdIntento INT,
    @IdUsuario INT,
    @Orden     INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Intento WHERE IdIntento = @IdIntento AND IdUsuario = @IdUsuario AND Estado = 'EnCurso')
        THROW 50023, N'El intento no existe, no es suyo o ya finalizó.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.IntentoDetalle WHERE IdIntento = @IdIntento AND Orden = @Orden)
        THROW 50024, N'La pregunta solicitada no existe en este intento.', 1;

    SELECT d.IdPregunta, d.Orden, p.Enunciado, p.Dificultad, i.TotalPreguntas, d.IdRespuesta AS IdRespuestaElegida
    FROM dbo.IntentoDetalle d
    INNER JOIN dbo.Intento  i ON i.IdIntento  = d.IdIntento
    INNER JOIN dbo.Pregunta p ON p.IdPregunta = d.IdPregunta
    WHERE d.IdIntento = @IdIntento AND d.Orden = @Orden;

    SELECT r.IdRespuesta, r.Descripcion
    FROM dbo.IntentoDetalle d
    INNER JOIN dbo.Respuesta r ON r.IdPregunta = d.IdPregunta
    WHERE d.IdIntento = @IdIntento AND d.Orden = @Orden
    ORDER BY r.IdRespuesta;
END
GO

-- Guarda (o cambia) la respuesta elegida. Repetir la llamada solo sobrescribe: no se acumulan puntos.
-- Una sola sentencia valida: el intento es del usuario, está en curso, y la opción pertenece a la pregunta.
CREATE OR ALTER PROCEDURE dbo.usp_Intento_GuardarRespuesta
    @IdIntento   INT,
    @IdUsuario   INT,
    @IdPregunta  INT,
    @IdRespuesta INT
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE d
    SET d.IdRespuesta = r.IdRespuesta, d.EsCorrecta = r.EsCorrecta, d.FechaRespuesta = SYSDATETIME()
    FROM dbo.IntentoDetalle d
    INNER JOIN dbo.Intento   i ON i.IdIntento = d.IdIntento
    INNER JOIN dbo.Respuesta r ON r.IdRespuesta = @IdRespuesta AND r.IdPregunta = d.IdPregunta
    WHERE d.IdIntento = @IdIntento AND d.IdPregunta = @IdPregunta
      AND i.IdUsuario = @IdUsuario AND i.Estado = 'EnCurso';

    IF @@ROWCOUNT = 0 THROW 50025, N'No se pudo guardar la respuesta (intento, pregunta u opción no válidos).', 1;
END
GO

-- Para la capa de Lógica: lo respondido y si cada respuesta fue correcta. Sin respuesta cuenta como incorrecta.
CREATE OR ALTER PROCEDURE dbo.usp_Intento_ObtenerParaCalificar
    @IdIntento INT,
    @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Intento WHERE IdIntento = @IdIntento AND IdUsuario = @IdUsuario AND Estado = 'EnCurso')
        THROW 50023, N'El intento no existe, no es suyo o ya finalizó.', 1;

    SELECT d.IdPregunta, d.Orden, d.IdRespuesta, CAST(ISNULL(d.EsCorrecta, 0) AS BIT) AS EsCorrecta
    FROM dbo.IntentoDetalle d
    WHERE d.IdIntento = @IdIntento
    ORDER BY d.Orden;
END
GO

-- Cierra el intento con la nota que calculó la capa de Lógica. Solo funciona una vez por intento.
CREATE OR ALTER PROCEDURE dbo.usp_Intento_Finalizar
    @IdIntento INT,
    @IdUsuario INT,
    @Aciertos  INT,
    @Nota      DECIMAL(5,2),
    @Aprobado  BIT
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dbo.Intento
    SET Estado = 'Finalizado', FechaFin = SYSDATETIME(), Aciertos = @Aciertos, Nota = @Nota, Aprobado = @Aprobado
    WHERE IdIntento = @IdIntento AND IdUsuario = @IdUsuario AND Estado = 'EnCurso';

    IF @@ROWCOUNT = 0 THROW 50026, N'El intento no existe, no es suyo o ya fue finalizado.', 1;
END
GO

-- Resultado detallado de un intento finalizado. Lo puede ver su dueño o un administrador.
--   Resultado 1: resumen del intento
--   Resultado 2: una fila por pregunta (qué eligió, cuál era la correcta, si acertó)
CREATE OR ALTER PROCEDURE dbo.usp_Intento_ObtenerResultado
    @IdIntento INT,
    @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.Intento
        WHERE IdIntento = @IdIntento AND (IdUsuario = @IdUsuario OR dbo.fn_EsAdministrador(@IdUsuario) = 1))
        THROW 50023, N'El intento no existe o no tiene permiso para verlo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Intento WHERE IdIntento = @IdIntento AND Estado = 'Finalizado')
        THROW 50027, N'El intento aún no ha finalizado.', 1;

    SELECT i.IdIntento, i.IdUsuario, u.Correo, pe.Nombre + N' ' + pe.Apellidos AS NombreCompleto,
           i.FechaInicio, i.FechaFin, i.TotalPreguntas, i.Aciertos, i.Nota, i.Aprobado
    FROM dbo.Intento i
    INNER JOIN dbo.Usuario u  ON u.IdUsuario = i.IdUsuario
    INNER JOIN dbo.Persona pe ON pe.IdPersona = u.IdPersona
    WHERE i.IdIntento = @IdIntento;

    SELECT d.Orden, d.IdPregunta, p.Enunciado, p.Dificultad,
           d.IdRespuesta AS IdRespuestaElegida, re.Descripcion AS RespuestaElegida,
           rc.Descripcion AS RespuestaCorrecta,
           CAST(ISNULL(d.EsCorrecta, 0) AS BIT) AS EsCorrecta
    FROM dbo.IntentoDetalle d
    INNER JOIN dbo.Pregunta  p  ON p.IdPregunta = d.IdPregunta
    LEFT  JOIN dbo.Respuesta re ON re.IdRespuesta = d.IdRespuesta
    LEFT  JOIN dbo.Respuesta rc ON rc.IdPregunta = d.IdPregunta AND rc.EsCorrecta = 1
    WHERE d.IdIntento = @IdIntento
    ORDER BY d.Orden;
END
GO

-- Historial: cada usuario ve solo los suyos; el administrador ve todos.
CREATE OR ALTER PROCEDURE dbo.usp_Intento_ListarHistorial
    @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @EsAdmin BIT = dbo.fn_EsAdministrador(@IdUsuario);

    SELECT i.IdIntento, i.IdUsuario, u.Correo, pe.Nombre + N' ' + pe.Apellidos AS NombreCompleto,
           i.FechaInicio, i.FechaFin, i.Estado, i.TotalPreguntas, i.Aciertos, i.Nota, i.Aprobado
    FROM dbo.Intento i
    INNER JOIN dbo.Usuario u  ON u.IdUsuario = i.IdUsuario
    INNER JOIN dbo.Persona pe ON pe.IdPersona = u.IdPersona
    WHERE @EsAdmin = 1 OR i.IdUsuario = @IdUsuario
    ORDER BY i.FechaInicio DESC;
END
GO

/* ---------------------------------------------------------------------
   3. DATOS INICIALES
   --------------------------------------------------------------------- */

-- Roles y tipos
IF NOT EXISTS (SELECT 1 FROM dbo.Rol)
    INSERT INTO dbo.Rol (Nombre) VALUES (N'Administrador'), (N'Estudiante');
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Tipo)
    INSERT INTO dbo.Tipo (Nombre) VALUES (N'Estudiante'), (N'Docente'), (N'Administrativo');
GO

-- Usuarios de prueba (claves con PBKDF2, ver encabezado del script)
IF NOT EXISTS (SELECT 1 FROM dbo.Usuario)
BEGIN
    INSERT INTO dbo.Persona (Identificacion, Nombre, Apellidos, Telefono, IdTipo)
    VALUES (N'000000001', N'Administrador', N'del Sistema', NULL, (SELECT IdTipo FROM dbo.Tipo WHERE Nombre = N'Administrativo')),
           (N'000000002', N'Estudiante',    N'de Prueba',   NULL, (SELECT IdTipo FROM dbo.Tipo WHERE Nombre = N'Estudiante'));

    INSERT INTO dbo.Usuario (IdPersona, IdRol, Correo, ClaveHash, ClaveSalt, Iteraciones)
    VALUES ((SELECT IdPersona FROM dbo.Persona WHERE Identificacion = N'000000001'),
            (SELECT IdRol FROM dbo.Rol WHERE Nombre = N'Administrador'),
            N'admin@examen.local', 0x9863FE9786EBCF9370865423E26154831E18429BF41CFFFDDFE15AB74EB41C9C, 0xA3F1C2D4E5B697881A2B3C4D5E6F7081, 100000),
           ((SELECT IdPersona FROM dbo.Persona WHERE Identificacion = N'000000002'),
            (SELECT IdRol FROM dbo.Rol WHERE Nombre = N'Estudiante'),
            N'estudiante@examen.local', 0x2F7B5EF79722E47C98FB875CC3F41A1223F20E192C28408C038E95CB7B6AAB33, 0x0F1E2D3C4B5A69788796A5B4C3D2E1F0, 100000);
END
GO

-- Banco de 20 preguntas de Cultura General: 10 fáciles (Dificultad = 'Facil') y 10 muy difíciles ('Dificil').
-- Hay preguntas con 2, 3 y 4 opciones a propósito: la interfaz no puede asumir cuántas hay.
IF NOT EXISTS (SELECT 1 FROM dbo.Pregunta)
BEGIN
    DECLARE @Seed TABLE (
        N INT PRIMARY KEY, Dificultad VARCHAR(10) NOT NULL, Enunciado NVARCHAR(500) NOT NULL,
        O1 NVARCHAR(300) NOT NULL, O2 NVARCHAR(300) NOT NULL, O3 NVARCHAR(300) NULL, O4 NVARCHAR(300) NULL,
        Correcta TINYINT NOT NULL);

    INSERT INTO @Seed (N, Dificultad, Enunciado, O1, O2, O3, O4, Correcta) VALUES
    (1, 'Facil', N'¿Cuál es la capital de Francia?',
         N'Roma',
         N'París',
         N'Madrid',
         N'Berlín', 2),
    (2, 'Facil', N'¿Cuál es el planeta más cercano al Sol?',
         N'Venus',
         N'Marte',
         N'Mercurio',
         N'Júpiter', 3),
    (3, 'Facil', N'¿Quién pintó la Mona Lisa?',
         N'Leonardo da Vinci',
         N'Miguel Ángel',
         N'Pablo Picasso',
         N'Vincent van Gogh', 1),
    (4, 'Facil', N'¿Cuál es el océano más grande del mundo?',
         N'Atlántico',
         N'Índico',
         N'Ártico',
         N'Pacífico', 4),
    (5, 'Facil', N'El Sol es una estrella.',
         N'Verdadero',
         N'Falso',
         NULL,
         NULL, 1),
    (6, 'Facil', N'¿Cuántos días tiene un año bisiesto?',
         N'365',
         N'366',
         N'364',
         N'367', 2),
    (7, 'Facil', N'¿Qué gas necesitan respirar los seres humanos para vivir?',
         N'Nitrógeno',
         N'Helio',
         N'Oxígeno',
         NULL, 3),
    (8, 'Facil', N'¿Cuál es el animal terrestre más grande?',
         N'El elefante africano',
         N'La jirafa',
         N'El rinoceronte',
         N'El hipopótamo', 1),
    (9, 'Facil', N'¿Cuál es la capital de Costa Rica?',
         N'Cartago',
         N'Heredia',
         N'Alajuela',
         N'San José', 4),
    (10, 'Facil', N'La Gran Muralla China se puede ver a simple vista desde la Luna.',
         N'Verdadero',
         N'Falso',
         NULL,
         NULL, 2),
    (11, 'Dificil', N'¿Qué tratado de 1648 puso fin a la Guerra de los Treinta Años?',
         N'Tratado de Utrecht',
         N'Paz de Westfalia',
         N'Tratado de Tordesillas',
         N'Congreso de Viena', 2),
    (12, 'Dificil', N'¿Qué elemento químico tiene el número atómico 74?',
         N'Osmio',
         N'Renio',
         N'Platino',
         N'Wolframio (tungsteno)', 4),
    (13, 'Dificil', N'¿Quién es el autor de la novela «Las ciudades invisibles»?',
         N'Italo Calvino',
         N'Umberto Eco',
         N'Primo Levi',
         N'Cesare Pavese', 1),
    (14, 'Dificil', N'¿Cuál es la capital de Burkina Faso?',
         N'Bamako',
         N'Niamey',
         N'Uagadugú',
         N'Acra', 3),
    (15, 'Dificil', N'¿En qué año cayó Constantinopla en manos del Imperio otomano?',
         N'1492',
         N'1389',
         N'1453',
         NULL, 3),
    (16, 'Dificil', N'¿Qué matemático demostró el Último Teorema de Fermat (demostración publicada en 1995)?',
         N'Grigori Perelman',
         N'Andrew Wiles',
         N'Terence Tao',
         N'John Nash', 2),
    (17, 'Dificil', N'¿Qué compositor escribió la ópera «Peter Grimes» (1945)?',
         N'Edward Elgar',
         N'Gustav Holst',
         N'Ralph Vaughan Williams',
         N'Benjamin Britten', 4),
    (18, 'Dificil', N'¿Cuál es el río más largo de Europa?',
         N'Volga',
         N'Danubio',
         N'Rin',
         NULL, 1),
    (19, 'Dificil', N'¿Qué país fue el primero en conceder el voto a las mujeres en elecciones nacionales, en 1893?',
         N'Finlandia',
         N'Australia',
         N'Nueva Zelanda',
         N'Reino Unido', 3),
    (20, 'Dificil', N'¿Quién fue el último emperador de la dinastía Qing?',
         N'Guangxu',
         N'Kangxi',
         N'Yongzheng',
         N'Puyi', 4);

    BEGIN TRAN;

        INSERT INTO dbo.Pregunta (Enunciado, Dificultad)
        SELECT Enunciado, Dificultad FROM @Seed ORDER BY N;

        INSERT INTO dbo.Respuesta (IdPregunta, Descripcion, EsCorrecta)
        SELECT p.IdPregunta, v.Descripcion, CASE WHEN v.Pos = s.Correcta THEN 1 ELSE 0 END
        FROM @Seed s
        INNER JOIN dbo.Pregunta p ON p.Enunciado = s.Enunciado
        CROSS APPLY (VALUES (1, s.O1), (2, s.O2), (3, s.O3), (4, s.O4)) v (Pos, Descripcion)
        WHERE v.Descripcion IS NOT NULL
        ORDER BY s.N, v.Pos;

    COMMIT TRAN;
END
GO

/* ---------------------------------------------------------------------
   4. VERIFICACIÓN (debe mostrar 20 preguntas: 10 fáciles, 10 difíciles, 0 con problemas)
   --------------------------------------------------------------------- */
SELECT
    (SELECT COUNT(*) FROM dbo.Pregunta) AS TotalPreguntas,
    (SELECT COUNT(*) FROM dbo.Pregunta WHERE Dificultad = 'Facil')   AS Faciles,
    (SELECT COUNT(*) FROM dbo.Pregunta WHERE Dificultad = 'Dificil') AS Dificiles,
    (SELECT COUNT(*) FROM dbo.Pregunta p
      WHERE (SELECT COUNT(*) FROM dbo.Respuesta r WHERE r.IdPregunta = p.IdPregunta AND r.EsCorrecta = 1) <> 1
         OR (SELECT COUNT(*) FROM dbo.Respuesta r WHERE r.IdPregunta = p.IdPregunta) < 2) AS PreguntasConProblemas,
    (SELECT COUNT(*) FROM dbo.Usuario) AS Usuarios;
GO
