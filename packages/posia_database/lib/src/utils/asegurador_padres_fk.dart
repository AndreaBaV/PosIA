/// Garantiza filas padre antes de escrituras con FOREIGN KEY (sync v33).
library;

import 'package:posia_core/posia_core.dart';
import 'package:sqflite/sqflite.dart';

/// Inserta stubs minimos cuando un evento hijo llega antes que su padre.
///
/// Cubre todas las tablas con REFERENCES en [MigracionIntegridadReferencial].
class AseguradorPadresFk {
	AseguradorPadresFk(this._baseDatos);

	final DatabaseExecutor _baseDatos;

	static const _tiendaSync = 'tienda-sync';

	/// Verifica existencia del padre antes de insertar un stub.
	///
	/// **No redirigir a la conexion de escritura.** `aplicarEvento` envuelve los
	/// eventos transaccionales en `_baseDatos.transaction(...)` sobre esa misma
	/// conexion, y sqflite serializa las operaciones por conexion: una consulta
	/// lanzada aparte quedaria encolada detras de la transaccion mientras la
	/// transaccion espera la consulta — deadlock, la app entera se cuelga.
	///
	/// El riesgo que motivo el intento (un snapshot de lectura retrasado hace
	/// creer que el padre no existe y genera un stub) se atacó en su origen:
	/// la base ya no vive en una carpeta sincronizada, asi que el `-shm` se
	/// mantiene al dia y la conexion de lectura ve el WAL.
	Future<bool> _existe(String tabla, String id) async {
		final filas = await _baseDatos.query(
			tabla,
			where: 'id = ?',
			whereArgs: [id],
			limit: 1,
		);
		return filas.isNotEmpty;
	}

	/// El índice único `(tienda_id, codigo_barras)` no admite dos productos
	/// activos con el mismo código. Un stub FK (p. ej. el id de un empaque)
	/// no puede copiar el código interno del padre: al poner el ticket en
	/// espera SQLite aborta y el cajero no puede apartar el carrito.
	Future<String> _codigoBarrasStubSeguro({
		required String tiendaId,
		required String productoId,
		required String codigo,
	}) async {
		final limpio = codigo.trim();
		if (limpio.isEmpty) {
			return '';
		}
		final filas = await _baseDatos.query(
			'products',
			columns: ['id'],
			where:
				'tienda_id = ? AND codigo_barras = ? AND activo = 1 AND id != ?',
			whereArgs: [tiendaId, limpio, productoId],
			limit: 1,
		);
		return filas.isEmpty ? limpio : '';
	}

	Future<void> asegurarTienda(String? tiendaId) async {
		if (tiendaId == null || tiendaId.trim().isEmpty) {
			return;
		}
		if (await _existe('stores', tiendaId)) {
			return;
		}
		await _baseDatos.insert(
			'stores',
			{
				'id': tiendaId,
				'nombre': 'Tienda',
				'direccion': '',
				'activa': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarListaPrecios(String? listaId) async {
		if (listaId == null || listaId.trim().isEmpty) {
			return;
		}
		if (await _existe('price_lists', listaId)) {
			return;
		}
		await _baseDatos.insert(
			'price_lists',
			{
				'id': listaId,
				'nombre': 'Lista de precios',
				'activa': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarCategoria(String? categoriaId) async {
		if (categoriaId == null || categoriaId.trim().isEmpty) {
			return;
		}
		if (await _existe('categories', categoriaId)) {
			return;
		}
		await _baseDatos.insert(
			'categories',
			{
				'id': categoriaId,
				'nombre': 'Categoría',
				'icono': 'shopping_basket',
				'color_hex': '#4CAF50',
				'orden': 0,
				'activa': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarProveedor(String? proveedorId) async {
		if (proveedorId == null || proveedorId.trim().isEmpty) {
			return;
		}
		if (await _existe('proveedores', proveedorId)) {
			return;
		}
		// Stub FK local: no debe subirse al catálogo Neon como proveedor real.
		await _baseDatos.insert(
			'proveedores',
			{
				'id': proveedorId,
				'nombre': 'Proveedor',
				'contacto': '',
				'telefono': '',
				'activo': 1,
				'email': '',
				'rfc': '',
				'direccion': '',
				'notas': '__stub_fk__',
				'dias_credito': 0,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarCliente(String? clienteId) async {
		if (clienteId == null || clienteId.trim().isEmpty) {
			return;
		}
		if (await _existe('customers', clienteId)) {
			return;
		}
		await _baseDatos.insert(
			'customers',
			{
				'id': clienteId,
				'nombre': 'Cliente',
				'lista_precios_id': null,
				'credito_habilitado': 0,
				'activo': 1,
				'telefono': '',
				'email': '',
				'rfc': '',
				'direccion': '',
				// Stub FK local: no debe subirse a Neon como cliente real.
				'notas': '__stub_fk__',
				'dias_credito': DIAS_CREDITO_PREDETERMINADO,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarRolPersonalizado(
		String? rolId, {
		String? tiendaId,
	}) async {
		if (rolId == null || rolId.trim().isEmpty) {
			return;
		}
		if (await _existe('roles_personalizados', rolId)) {
			return;
		}
		await asegurarTienda(tiendaId);
		await _baseDatos.insert(
			'roles_personalizados',
			{
				'id': rolId,
				'nombre': 'Rol',
				'descripcion': '',
				'permisos_json': '[]',
				'categorias_json': '[]',
				'activo': 1,
				'tienda_id': tiendaId,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarUsuario(
		String? usuarioId, {
		String? tiendaId,
	}) async {
		if (usuarioId == null || usuarioId.trim().isEmpty) {
			return;
		}
		if (await _existe('usuarios', usuarioId)) {
			return;
		}
		await asegurarTienda(tiendaId);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'usuarios',
			{
				'id': usuarioId,
				'nombre': 'Usuario',
				'codigo': 'sync-${usuarioId.replaceAll('-', '')}',
				'pin_credencial': 'sync',
				'rol': RolUsuario.empleado.name,
				'tienda_id': tiendaId,
				'activo': 1,
				'creado_en': ahora,
				'actualizado_en': ahora,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarVendedor(
		String? vendedorId, {
		String? tiendaId,
	}) async {
		if (vendedorId == null || vendedorId.trim().isEmpty) {
			return;
		}
		if (await _existe('vendedores', vendedorId)) {
			return;
		}
		await asegurarTienda(tiendaId);
		await _baseDatos.insert(
			'vendedores',
			{
				'id': vendedorId,
				'nombre': 'Vendedor',
				'codigo': '000',
				'activo': 1,
				'tienda_id': tiendaId,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarAlmacen(
		String? almacenId, {
		String? tiendaId,
	}) async {
		if (almacenId == null || almacenId.trim().isEmpty) {
			return;
		}
		if (await _existe('almacenes', almacenId)) {
			return;
		}
		await asegurarTienda(tiendaId);
		await _baseDatos.insert(
			'almacenes',
			{
				'id': almacenId,
				'nombre': 'Almacén',
				'tienda_id': tiendaId,
				'activo': 1,
				'radio_metros': 150,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarTurnoCaja(
		String? turnoId, {
		String? tiendaId,
	}) async {
		if (turnoId == null || turnoId.trim().isEmpty) {
			return;
		}
		if (await _existe('cash_shifts', turnoId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId! : _tiendaSync;
		await asegurarTienda(tienda);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'cash_shifts',
			{
				'id': turnoId,
				'tienda_id': tienda,
				'caja_id': 'sync',
				'fondo_inicial': 0.0,
				'total_efectivo': 0.0,
				'total_tarjeta': 0.0,
				'total_transferencia': 0.0,
				'total_ventas': 0.0,
				'cantidad_ventas': 0,
				'abierto_en': ahora,
				'estado': EstadoTurnoCaja.cerrado.name,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarVenta(
		String? ventaId, {
		String? tiendaId,
	}) async {
		if (ventaId == null || ventaId.trim().isEmpty) {
			return;
		}
		if (await _existe('sales', ventaId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId! : _tiendaSync;
		await asegurarTienda(tienda);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'sales',
			{
				'id': ventaId,
				'tienda_id': tienda,
				'caja_id': 'sync',
				'metodo_pago': MetodoPago.efectivo.name,
				'total': 0.0,
				'creada_en': ahora,
				'estado': EstadoVenta.completada.name,
				'descuento_ticket': 0.0,
				'credito_liquidado': 0,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarTraspaso(String? traspasoId) async {
		if (traspasoId == null || traspasoId.trim().isEmpty) {
			return;
		}
		if (await _existe('transfers', traspasoId)) {
			return;
		}
		await asegurarTienda(_tiendaSync);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'transfers',
			{
				'id': traspasoId,
				'tienda_origen_id': _tiendaSync,
				'tienda_destino_id': _tiendaSync,
				'estado': EstadoTraspaso.solicitado.name,
				'solicitado_en': ahora,
				'notas': '',
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarCompra(
		String? compraId, {
		String? tiendaId,
		String? proveedorId,
	}) async {
		if (compraId == null || compraId.trim().isEmpty) {
			return;
		}
		if (await _existe('purchases', compraId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId : null;
		if (tienda != null) {
			await asegurarTienda(tienda);
		}
		await asegurarProveedor(proveedorId ?? 'proveedor-sync');
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'purchases',
			{
				'id': compraId,
				'tienda_id': tienda,
				'proveedor_id': proveedorId ?? 'proveedor-sync',
				'fecha_compra': ahora,
				'notas': '',
				'total': 0.0,
				'creada_en': ahora,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarPedido(
		String? pedidoId, {
		String? tiendaId,
	}) async {
		if (pedidoId == null || pedidoId.trim().isEmpty) {
			return;
		}
		if (await _existe('orders', pedidoId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId! : _tiendaSync;
		await asegurarTienda(tienda);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'orders',
			{
				'id': pedidoId,
				'tienda_id': tienda,
				'nombre_entrega': '',
				'telefono_entrega': '',
				'direccion_entrega': '',
				'es_credito': 0,
				'metodo_pago': MetodoPago.efectivo.name,
				'total': 0.0,
				'notas': '',
				'estado': EstadoPedido.recibido.name,
				'creado_en': ahora,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarCotizacion(
		String? cotizacionId, {
		String? tiendaId,
	}) async {
		if (cotizacionId == null || cotizacionId.trim().isEmpty) {
			return;
		}
		if (await _existe('quotes', cotizacionId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId! : _tiendaSync;
		await asegurarTienda(tienda);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'quotes',
			{
				'id': cotizacionId,
				'tienda_id': tienda,
				'nombre': '',
				'total': 0.0,
				'notas': '',
				'vigencia_dias': 15,
				'creada_en': ahora,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarTicketEspera(
		String? ticketId, {
		String? tiendaId,
	}) async {
		if (ticketId == null || ticketId.trim().isEmpty) {
			return;
		}
		if (await _existe('held_tickets', ticketId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId! : _tiendaSync;
		await asegurarTienda(tienda);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'held_tickets',
			{
				'id': ticketId,
				'tienda_id': tienda,
				'caja_id': 'sync',
				'notas': '',
				'descuento_ticket': 0.0,
				'total': 0.0,
				'creado_en': ahora,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarLotePromocion(String? loteId) async {
		if (loteId == null || loteId.trim().isEmpty) {
			return;
		}
		if (await _existe('lotes_promocion', loteId)) {
			return;
		}
		await _baseDatos.insert(
			'lotes_promocion',
			{
				'id': loteId,
				'codigo_externo': loteId,
				'nombre': 'Lote promoción',
				'cantidad_minima': 1.0,
				'precio_unitario': 0.0,
				'activo': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarTipoPresentacion(String? tipoId) async {
		if (tipoId == null || tipoId.trim().isEmpty) {
			return;
		}
		if (await _existe('tipos_presentacion', tipoId)) {
			return;
		}
		await _baseDatos.insert(
			'tipos_presentacion',
			{
				'id': tipoId,
				'nombre': 'Presentación',
				'unidad': UnidadMedida.pieza.name,
				'activo': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarPeriodoNomina(
		String? periodoId, {
		String? tiendaId,
	}) async {
		if (periodoId == null || periodoId.trim().isEmpty) {
			return;
		}
		if (await _existe('periodos_nomina', periodoId)) {
			return;
		}
		await asegurarTienda(tiendaId);
		final ahora = DateTime.now().toUtc().toIso8601String();
		await _baseDatos.insert(
			'periodos_nomina',
			{
				'id': periodoId,
				'tienda_id': tiendaId,
				'inicio_en': ahora,
				'fin_en': ahora,
				'estado': 'abierto',
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarDesafioAsistencia(
		String? desafioId, {
		String? tiendaId,
	}) async {
		if (desafioId == null || desafioId.trim().isEmpty) {
			return;
		}
		if (await _existe('desafios_asistencia', desafioId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId! : _tiendaSync;
		await asegurarTienda(tienda);
		final expira = DateTime.now().toUtc().add(const Duration(hours: 1));
		await _baseDatos.insert(
			'desafios_asistencia',
			{
				'id': desafioId,
				'tienda_id': tienda,
				'pin_hash': 'sync',
				'expira_en': expira.toIso8601String(),
				'creado_por': 'sync',
				'radio_metros': 150,
				'activo': 0,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarProducto(
		String? productoId, {
		String? tiendaId,
		String? nombreSnapshot,
		String? codigoBarrasSnapshot,
		double? precioSnapshot,
		String? unidadMedidaSnapshot,
		String? moduloVerticalSnapshot,
		String? categoriaIdSnapshot,
	}) async {
		if (productoId == null || productoId.trim().isEmpty) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId!.trim() : _tiendaSync;
		if (await _existe('products', productoId)) {
			await _enriquecerStubProductoSiAplica(
				productoId,
				nombreSnapshot: nombreSnapshot,
				codigoBarrasSnapshot: codigoBarrasSnapshot,
				precioSnapshot: precioSnapshot,
				unidadMedidaSnapshot: unidadMedidaSnapshot,
				moduloVerticalSnapshot: moduloVerticalSnapshot,
				categoriaIdSnapshot: categoriaIdSnapshot,
			);
			return;
		}
		await asegurarTienda(tienda);
		final variante = await _variantePorId(productoId);
		if (variante != null) {
			// El carrito ya trata el id de una variante como si fuera un
			// producto (ver ServicioCaja.agregarVariante) — el stub FK debe
			// reflejar los datos reales de la variante, no un placeholder en
			// blanco, para no ensuciar el catalogo con "Producto" genericos.
			final nombrePadre = await _nombreProducto(variante['producto_padre_id']! as String);
			final codigoVariante = await _codigoBarrasStubSeguro(
				tiendaId: tienda,
				productoId: productoId,
				codigo: (variante['codigo_barras'] as String?) ?? '',
			);
			await _baseDatos.insert(
				'products',
				{
					'id': productoId,
					'nombre': nombrePadre != null
						? '$nombrePadre - ${variante['nombre']}'
						: variante['nombre'] as String,
					'codigo_barras': codigoVariante,
					'precio_base': variante['precio_base'],
					'unidad_medida': UnidadMedida.pieza.name,
					'ruta_imagen': '',
					'activo': variante['activo'],
					'tienda_id': tienda,
					'modulo_vertical': ModuloVertical.general.name,
					'notas': '',
					'costo_unitario': 0.0,
					'favorito_caja': 0,
					'permite_stock_negativo': 1,
				},
				conflictAlgorithm: ConflictAlgorithm.ignore,
			);
			if (!await _existe('products', productoId)) {
				await _baseDatos.insert(
					'products',
					{
						'id': productoId,
						'nombre': nombrePadre != null
							? '$nombrePadre - ${variante['nombre']}'
							: variante['nombre'] as String,
						'codigo_barras': '',
						'precio_base': variante['precio_base'],
						'unidad_medida': UnidadMedida.pieza.name,
						'ruta_imagen': '',
						'activo': 1,
						'tienda_id': tienda,
						'modulo_vertical': ModuloVertical.general.name,
						'notas': '',
						'costo_unitario': 0.0,
						'favorito_caja': 0,
						'permite_stock_negativo': 1,
					},
					conflictAlgorithm: ConflictAlgorithm.ignore,
				);
			}
			return;
		}
		final presentacion = await _presentacionPorId(productoId);
		if (presentacion != null) {
			// Mismo patron que variantes: el carrito usa el id de presentacion
			// como producto vendible. El padre FK debe conservar el concepto.
			await asegurarProducto(
				presentacion['producto_id'] as String?,
				tiendaId: tienda,
			);
			final nombrePadre = await _nombreProducto(
				presentacion['producto_id']! as String,
			);
			final precio = (presentacion['precio'] as num?)?.toDouble();
			final codigoPresentacion = await _codigoBarrasStubSeguro(
				tiendaId: tienda,
				productoId: productoId,
				codigo: (presentacion['codigo_barras'] as String?) ?? '',
			);
			await _baseDatos.insert(
				'products',
				{
					'id': productoId,
					'nombre': nombrePadre != null
						? '$nombrePadre - ${presentacion['nombre']}'
						: presentacion['nombre'] as String,
					'codigo_barras': codigoPresentacion,
					'precio_base': precio ?? 0.0,
					'unidad_medida': UnidadMedida.pieza.name,
					'ruta_imagen': '',
					'activo': presentacion['activo'],
					'tienda_id': tienda,
					'modulo_vertical': ModuloVertical.general.name,
					// Stub local para satisfacer FK de held_ticket_lines; no es
					// un producto de catalogo y no debe proyectarse a Neon.
					'notas': '__stub_fk__',
					'costo_unitario': 0.0,
					'favorito_caja': 0,
					'permite_stock_negativo': 1,
				},
				conflictAlgorithm: ConflictAlgorithm.ignore,
			);
			if (!await _existe('products', productoId)) {
				await _baseDatos.insert(
					'products',
					{
						'id': productoId,
						'nombre': nombrePadre != null
							? '$nombrePadre - ${presentacion['nombre']}'
							: presentacion['nombre'] as String,
						'codigo_barras': '',
						'precio_base': precio ?? 0.0,
						'unidad_medida': UnidadMedida.pieza.name,
						'ruta_imagen': '',
						'activo': 1,
						'tienda_id': tienda,
						'modulo_vertical': ModuloVertical.general.name,
						'notas': '__stub_fk__',
						'costo_unitario': 0.0,
						'favorito_caja': 0,
						'permite_stock_negativo': 1,
					},
					conflictAlgorithm: ConflictAlgorithm.ignore,
				);
			}
			return;
		}
		final nombre = (nombreSnapshot ?? '').trim().isNotEmpty
			? nombreSnapshot!.trim()
			: 'Producto';
		final codigo = await _codigoBarrasStubSeguro(
			tiendaId: tienda,
			productoId: productoId,
			codigo: codigoBarrasSnapshot ?? '',
		);
		final precio = precioSnapshot ?? 0.0;
		// Stub FK local: no debe subirse al catálogo Neon como producto real.
		// Sin la marca, este placeholder se replica y reemplaza al producto
		// legítimo que comparte su id en el resto de los equipos.
		// Si hay snapshot del ticket (nombre/precio/codigo), se usa para no
		// perder el concepto al recuperar el carrito apartado.
		await _baseDatos.insert(
			'products',
			{
				'id': productoId,
				'nombre': nombre,
				'codigo_barras': codigo,
				'precio_base': precio,
				'unidad_medida':
					unidadMedidaSnapshot ?? UnidadMedida.pieza.name,
				'ruta_imagen': '',
				'activo': 1,
				'tienda_id': tienda,
				'modulo_vertical':
					moduloVerticalSnapshot ?? ModuloVertical.general.name,
				'categoria_id': categoriaIdSnapshot,
				'notas': '__stub_fk__',
				'costo_unitario': 0.0,
				'favorito_caja': 0,
				'permite_stock_negativo': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
		if (!await _existe('products', productoId)) {
			await _baseDatos.insert(
				'products',
				{
					'id': productoId,
					'nombre': nombre,
					'codigo_barras': '',
					'precio_base': precio,
					'unidad_medida':
						unidadMedidaSnapshot ?? UnidadMedida.pieza.name,
					'ruta_imagen': '',
					'activo': 1,
					'tienda_id': tienda,
					'modulo_vertical':
						moduloVerticalSnapshot ?? ModuloVertical.general.name,
					'categoria_id': categoriaIdSnapshot,
					'notas': '__stub_fk__',
					'costo_unitario': 0.0,
					'favorito_caja': 0,
					'permite_stock_negativo': 1,
				},
				conflictAlgorithm: ConflictAlgorithm.ignore,
			);
		}
	}

	/// Si ya existe un stub generico, lo enriquece con el snapshot del ticket.
	Future<void> _enriquecerStubProductoSiAplica(
		String productoId, {
		String? nombreSnapshot,
		String? codigoBarrasSnapshot,
		double? precioSnapshot,
		String? unidadMedidaSnapshot,
		String? moduloVerticalSnapshot,
		String? categoriaIdSnapshot,
	}) async {
		final nombre = (nombreSnapshot ?? '').trim();
		if (nombre.isEmpty) {
			return;
		}
		final filas = await _baseDatos.query(
			'products',
			where: 'id = ?',
			whereArgs: [productoId],
			limit: 1,
		);
		if (filas.isEmpty) {
			return;
		}
		final fila = filas.first;
		final notas = (fila['notas'] as String? ?? '').trim();
		final nombreActual = (fila['nombre'] as String? ?? '').trim();
		final codigoActual = (fila['codigo_barras'] as String? ?? '').trim();
		final precioActual = (fila['precio_base'] as num?)?.toDouble() ?? 0.0;
		final esStub = notas == '__stub_fk__' ||
			(nombreActual == 'Producto' &&
				codigoActual.isEmpty &&
				precioActual == 0.0);
		if (!esStub) {
			return;
		}
		final tiendaFila = (fila['tienda_id'] as String? ?? '').trim();
		final valores = <String, Object?>{
			'nombre': nombre,
			if (precioSnapshot != null) 'precio_base': precioSnapshot,
			if (unidadMedidaSnapshot != null)
				'unidad_medida': unidadMedidaSnapshot,
			if (moduloVerticalSnapshot != null)
				'modulo_vertical': moduloVerticalSnapshot,
			if (categoriaIdSnapshot != null)
				'categoria_id': categoriaIdSnapshot,
			'notas': '__stub_fk__',
		};
		if (codigoBarrasSnapshot != null) {
			valores['codigo_barras'] = await _codigoBarrasStubSeguro(
				tiendaId: tiendaFila.isNotEmpty ? tiendaFila : _tiendaSync,
				productoId: productoId,
				codigo: codigoBarrasSnapshot,
			);
		}
		await _baseDatos.update(
			'products',
			valores,
			where: 'id = ?',
			whereArgs: [productoId],
		);
	}

	Future<Map<String, Object?>?> _variantePorId(String id) async {
		final filas = await _baseDatos.query(
			'product_variants',
			where: 'id = ?',
			whereArgs: [id],
			limit: 1,
		);
		return filas.isEmpty ? null : filas.first;
	}

	Future<Map<String, Object?>?> _presentacionPorId(String id) async {
		final filas = await _baseDatos.query(
			'presentaciones_producto',
			where: 'id = ?',
			whereArgs: [id],
			limit: 1,
		);
		return filas.isEmpty ? null : filas.first;
	}

	Future<String?> _nombreProducto(String productoId) async {
		final filas = await _baseDatos.query(
			'products',
			columns: ['nombre'],
			where: 'id = ?',
			whereArgs: [productoId],
			limit: 1,
		);
		return filas.isEmpty ? null : filas.first['nombre'] as String?;
	}

	Future<void> asegurarLoteFarmacia(
		String? loteId, {
		String? productoId,
		String? tiendaId,
	}) async {
		if (loteId == null || loteId.trim().isEmpty) {
			return;
		}
		if (await _existe('pharmacy_lots', loteId)) {
			return;
		}
		final tienda = tiendaId?.trim().isNotEmpty == true ? tiendaId! : _tiendaSync;
		final producto = productoId?.trim().isNotEmpty == true
			? productoId!.trim()
			: 'producto-sync';
		await asegurarProducto(producto, tiendaId: tienda);
		await asegurarTienda(tienda);
		final caduca = DateTime.now().toUtc().add(const Duration(days: 365));
		await _baseDatos.insert(
			'pharmacy_lots',
			{
				'id': loteId,
				'producto_id': producto,
				'tienda_id': tienda,
				'numero_lote': 'sync',
				'caduca_en': caduca.toIso8601String(),
				'cantidad': 0.0,
				'activo': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarPadresDeProducto({
		required String tiendaId,
		String? categoriaId,
		String? proveedorId,
	}) async {
		await asegurarTienda(tiendaId);
		await asegurarCategoria(categoriaId);
		await asegurarProveedor(proveedorId);
	}

	Future<void> asegurarPadresDeVenta(Venta venta) async {
		await asegurarTienda(venta.tiendaId);
		await asegurarCliente(venta.clienteId);
		await asegurarVendedor(venta.vendedorId, tiendaId: venta.tiendaId);
		await asegurarTurnoCaja(venta.turnoCajaId, tiendaId: venta.tiendaId);
		for (final linea in venta.lineas) {
			await asegurarProducto(linea.productoId, tiendaId: venta.tiendaId);
			await asegurarLoteFarmacia(
				linea.loteId,
				productoId: linea.productoId,
				tiendaId: venta.tiendaId,
			);
		}
	}

	Future<void> asegurarPadresDeLineaVenta({
		required String ventaId,
		required LineaVenta linea,
		String? tiendaId,
	}) async {
		await asegurarVenta(ventaId, tiendaId: tiendaId);
		await asegurarProducto(linea.productoId, tiendaId: tiendaId);
		await asegurarLoteFarmacia(
			linea.loteId,
			productoId: linea.productoId,
			tiendaId: tiendaId,
		);
	}

	Future<void> asegurarPadresDeTraspaso(Traspaso traspaso) async {
		await _asegurarUbicacionTraspaso(traspaso.tiendaOrigenId);
		await _asegurarUbicacionTraspaso(traspaso.tiendaDestinoId);
		final tiendaOrigenReal = esAlmacenCodificadoEnTraspaso(traspaso.tiendaOrigenId)
			? null
			: traspaso.tiendaOrigenId;
		for (final linea in traspaso.lineas) {
			await asegurarProducto(
				linea.productoId,
				tiendaId: tiendaOrigenReal,
			);
		}
	}

	/// Origen/destino de un traspaso puede ser una tienda o, codificado con
	/// [prefijoAlmacenTraspaso], un almacén — no crear una "tienda" falsa
	/// cuando en realidad es un almacén (ver [codificarAlmacenEnTraspaso]).
	///
	/// `transfers.tienda_origen_id`/`tienda_destino_id` tienen FK dura a
	/// `stores(id)` sin importar la codificación, así que aunque el almacén
	/// ya está garantizado por [asegurarAlmacen], también hace falta un stub
	/// (inactivo, nunca visible como tienda real) con el id literal
	/// codificado para que el INSERT en `transfers` no falle.
	Future<void> _asegurarUbicacionTraspaso(String ubicacionId) async {
		final almacenId = decodificarAlmacenEnTraspaso(ubicacionId);
		if (almacenId != null) {
			await asegurarAlmacen(almacenId);
			await _asegurarStubFkTransferencia(ubicacionId);
			return;
		}
		await asegurarTienda(ubicacionId);
	}

	Future<void> _asegurarStubFkTransferencia(String ubicacionId) async {
		if (await _existe('stores', ubicacionId)) {
			return;
		}
		await _baseDatos.insert(
			'stores',
			{
				'id': ubicacionId,
				'nombre': 'Tienda',
				'direccion': '',
				'activa': 0,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarPadresDeCompra(Compra compra) async {
		if (compra.tiendaId != null && compra.tiendaId!.trim().isNotEmpty) {
			await asegurarTienda(compra.tiendaId);
		}
		await asegurarProveedor(compra.proveedorId);
		for (final linea in compra.lineas) {
			await asegurarProducto(
				linea.productoId,
				tiendaId: compra.tiendaId ?? _tiendaSync,
			);
		}
	}

	Future<void> asegurarPadresDePedido(Pedido pedido) async {
		await asegurarTienda(pedido.tiendaId);
		await asegurarCliente(pedido.clienteId);
		await asegurarUsuario(pedido.asignadoAUsuarioId, tiendaId: pedido.tiendaId);
		await asegurarUsuario(pedido.creadoPorUsuarioId, tiendaId: pedido.tiendaId);
		await asegurarVenta(pedido.ventaId, tiendaId: pedido.tiendaId);
		for (final linea in pedido.lineas) {
			await asegurarProducto(linea.productoId, tiendaId: pedido.tiendaId);
		}
	}

	Future<void> asegurarPadresDeCotizacion(Cotizacion cotizacion) async {
		await asegurarTienda(cotizacion.tiendaId);
		await asegurarCliente(cotizacion.clienteId);
		await asegurarVendedor(cotizacion.vendedorId, tiendaId: cotizacion.tiendaId);
		for (final linea in cotizacion.lineas) {
			await asegurarProducto(linea.productoId, tiendaId: cotizacion.tiendaId);
		}
	}

	Future<void> asegurarPadresDeTicketEspera(TicketEnEspera ticket) async {
		await asegurarTienda(ticket.tiendaId);
		await asegurarCliente(ticket.clienteId);
		await asegurarVendedor(ticket.vendedorId, tiendaId: ticket.tiendaId);
		for (final linea in ticket.lineas) {
			await asegurarProducto(
				linea.productoId,
				tiendaId: ticket.tiendaId,
				nombreSnapshot: linea.nombreProducto,
				codigoBarrasSnapshot: linea.codigoBarras,
				precioSnapshot: linea.precioUnitario,
				unidadMedidaSnapshot: linea.unidadMedida.name,
				moduloVerticalSnapshot: linea.moduloVertical.name,
				categoriaIdSnapshot: linea.categoriaId,
			);
			if (linea.productoStockId != null &&
				linea.productoStockId != linea.productoId) {
				await asegurarProducto(
					linea.productoStockId,
					tiendaId: ticket.tiendaId,
				);
			}
			await asegurarLoteFarmacia(
				linea.loteId,
				productoId: linea.productoStockId ?? linea.productoId,
				tiendaId: ticket.tiendaId,
			);
		}
	}

	Future<void> asegurarPadresDeLotePromocion(LotePromocion lote) async {
		await asegurarLotePromocion(lote.id);
		for (final productoId in lote.productoIds) {
			await asegurarProducto(productoId);
		}
	}

	Future<void> asegurarCombo(String? comboId) async {
		if (comboId == null || comboId.trim().isEmpty) {
			return;
		}
		if (await _existe('combos', comboId)) {
			return;
		}
		await _baseDatos.insert(
			'combos',
			{
				'id': comboId,
				'nombre': 'Combo',
				'precio_combo': 0.0,
				'activo': 1,
			},
			conflictAlgorithm: ConflictAlgorithm.ignore,
		);
	}

	Future<void> asegurarPadresDeCombo(Combo combo) async {
		await asegurarCombo(combo.id);
		for (final miembro in combo.miembros) {
			await asegurarProducto(miembro.productoId);
		}
	}

	Future<void> asegurarPadresDePresentacion(PresentacionProducto presentacion) async {
		await asegurarProducto(presentacion.productoId);
		await asegurarTipoPresentacion(presentacion.tipoPresentacionId);
	}

	Future<void> asegurarPadresDeMovimientoInventario(
		MovimientoInventario movimiento,
	) async {
		await asegurarProducto(movimiento.productoId, tiendaId: movimiento.tiendaId);
		await asegurarTienda(movimiento.tiendaId);
		await asegurarProveedor(movimiento.proveedorId);
	}

	Future<void> asegurarPadresDeRegistroAsistencia(RegistroAsistencia registro) async {
		await asegurarUsuario(registro.usuarioId, tiendaId: registro.tiendaId);
		await asegurarTienda(registro.tiendaId);
		await asegurarDesafioAsistencia(registro.desafioId, tiendaId: registro.tiendaId);
	}

	Future<void> asegurarPadresDeLineaNomina(LineaNomina linea) async {
		await asegurarPeriodoNomina(linea.periodoId);
		await asegurarUsuario(linea.usuarioId);
	}
}
