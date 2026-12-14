#ifndef _COLORES_H_
#define _COLORES_H_

/**
 * @file colors.h
 * @brief Colores ANSI de la salida. Cada macro vale "" si los colores están
 *        desactivados (NO_COLOR, --no-color o -e), así que solo se pueden usar
 *        como argumento de un %s, no concatenadas a otra cadena.
 */

int         colors_enabled(void);
void        colors_disable(void);
const char *color(const char *code);

/*! COLORES NORMALES: */
#define NEGRO       color("\033[0;30m") 
#define ROJO        color("\033[0;31m")
#define VERDE       color("\033[0;32m")
#define AMARILLO    color("\033[0;33m")
#define AZUL        color("\033[0;34m")
#define MORADO      color("\033[0;35m")
#define CELESTE     color("\033[0;36m")
#define BLANCO      color("\033[0;37m")

/*! COLORES CON NEGRILLA: */
#define NNEGRO      color("\033[1;30m")
#define NROJO       color("\033[1;31m")
#define NVERDE      color("\033[1;32m")
#define NAMARILLO   color("\033[1;33m")
#define NAZUL       color("\033[1;34m")
#define NMORADO     color("\033[1;35m")
#define NCELESTE    color("\033[1;36m")
#define NBLANCO     color("\033[1;37m")

/*! COLORES OSCUROS: */
#define ONEGRO      color("\033[2;30m")
#define OROJO       color("\033[2;31m")
#define OVERDE      color("\033[2;32m")
#define OAMARILLO   color("\033[2;33m")
#define OAZUL       color("\033[2;34m")
#define OMORADO     color("\033[2;35m")
#define OCELESTE    color("\033[2;36m")
#define OBLANCO     color("\033[2;37m")

/*! COLORES CON CURSIVA: */
#define CNEGRO      color("\033[3;30m")
#define CROJO       color("\033[3;31m")
#define CVERDE      color("\033[3;32m")
#define CAMARILLO   color("\033[3;33m")
#define CAZUL       color("\033[3;34m")
#define CMORADO     color("\033[3;35m")
#define CCELESTE    color("\033[3;36m")
#define CBLANCO     color("\033[3;37m")

/*! COLORES SUBRAYADOS: */
#define SNEGRO      color("\033[4;30m")
#define SROJO       color("\033[4;31m")
#define SVERDE      color("\033[4;32m")
#define SAMARILLO   color("\033[4;33m")
#define SAZUL       color("\033[4;34m")
#define SMORADO     color("\033[4;35m")
#define SCELESTE    color("\033[4;36m")
#define SBLANCO     color("\033[4;37m")

/*! COLORES PARPADEANDO: */
#define PNEGRO      color("\033[5;30m")
#define PROJO       color("\033[5;31m")
#define PVERDE      color("\033[5;32m")
#define PAMARILLO   color("\033[5;33m")
#define PAZUL       color("\033[5;34m")
#define PMORADO     color("\033[5;35m")
#define PCELESTE    color("\033[5;36m")
#define PBLANCO     color("\033[5;37m")

/*! COLORES CON HIGHLIGHT: */
#define HNEGRO      color("\033[7;30m")
#define HROJO       color("\033[7;31m")
#define HVERDE      color("\033[7;32m")
#define HAMARILLO   color("\033[7;33m")
#define HAZUL       color("\033[7;34m")
#define HMORADO     color("\033[7;35m")
#define HCELESTE    color("\033[7;36m")
#define HBLANCO     color("\033[7;37m")

/*! COLORES TACHADOS: */
#define TNEGRO      color("\033[9;30m")
#define TROJO       color("\033[9;31m")
#define TVERDE      color("\033[9;32m")
#define TAMARILLO   color("\033[9;33m")
#define TAZUL       color("\033[9;34m")
#define TMORADO     color("\033[9;35m")
#define TCELESTE    color("\033[9;36m")
#define TBLANCO     color("\033[9;37m")

/*! COLOR POR DEFECTO: */
#define NORMAL      color("\033[0m")
#define NNORMAL     color("\033[1;0m")
#define ONORMAL     color("\033[2;0m")
#define CNORMAL     color("\033[3;0m")
#define SNORMAL     color("\033[4;0m")
#define PNORMAL     color("\033[5;0m")
#define HNORMAL     color("\033[7;0m")
#define TNORMAL     color("\033[9;0m")

#endif 
