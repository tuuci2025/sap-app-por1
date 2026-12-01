export interface POR1Row {
  DocEntry: number;
  LineNum: number;
  DocNum: number;
  CardCode: string;
  CardName: string;
  ItemCode: string;
  Dscription: string;
  ShipDate: string;
  OpenQty: number;
  Price: number;
  LineTotal: number;
  WhsCode: string;
  BlockNum: string;
  NumAtCard: string;
  U_PO_Notes_Intern: string;
  ShippedFrom: string;
  ShipMethodPO: string;
  ConfirmedDatePO: string;
}

export interface SapUser {
  code: string;
  name: string;
}

export interface ApiConfig {
  mode: 'mock' | 'proxy' | 'serviceLayer';
  baseUrl: string;
}

export interface ShipDateChangeLog {
  id?: string;
  timestamp: string;
  updatedBy: string;
  newDate: string;
  rowCount: number;
  rows: { DocEntry: number; LineNum: number; oldDate?: string }[];
}