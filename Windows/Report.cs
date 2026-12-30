namespace APlus;

static class Report
{
    // Use the editor's glyph outlines for the printed page. Preserve Unicode for search and copy.
    static string N(double number) => number.ToString("0.###", CultureInfo.InvariantCulture);
    static string ColorOp(Brush brush)
    {
        var c = ((SolidColorBrush)brush).Color;
        return $"{N(c.R/255d)} {N(c.G/255d)} {N(c.B/255d)} rg ";
    }
    public static void Write(O doc,string path)=>Draw(doc,path,-1,null);
    public static (DrawingImage image,int count) Page(O doc,int page)
    {
        DrawingImage? image=null;int count=0;
        Draw(doc,null,page,(value,total)=>{image=value;count=total;});
        return (image??throw new InvalidDataException("页码超出范围"),count);
    }
    static void Draw(O doc,string? path,int target,Action<DrawingImage,int>? preview)
    {
        var isBrief = doc["brief"] != null;
        int w = isBrief ? 842 : 1191, h = isBrief ? 595 : 842;
        var rows = doc.List("tasks").ToList();
        if (isBrief) { var map = rows.ToDictionary(t => t.I("id")); rows = doc.Arr("brief").Select(id => map[(int)id!]).ToList(); }
        int taskCount=isBrief?rows.Count:rows.Count(t=>t["phaseSummary"]==null);
        bool showOwners=!isBrief && rows.Any(t=>t["phaseSummary"]==null && t.S("owner")!="");
        List<List<(string title,O? task,O? summary,int depth)>> pages=[[]];
        var headings=new List<(string title,O summary)>();
        foreach(var row in rows)
        {
            var summary=row["phaseSummary"] as O;
            if(!isBrief){
                var pathParts=row.S("phase").Split(['/','／'],StringSplitOptions.TrimEntries|StringSplitOptions.RemoveEmptyEntries);
                int common=0;
                while(common<headings.Count && common<pathParts.Length && headings[common].title==pathParts[common])common++;
                headings.RemoveRange(common,headings.Count-common);
                var groups=row.Obj("groupSummaries");
                for(int i=common;i<pathParts.Length;i++)headings.Add((pathParts[i],groups.Obj(i.ToString())));
                // Carry the active named levels across a page break, including their full summaries.
                int first=Math.Max(common,headings.Count-28);
                if(pages[^1].Count>0 && pages[^1].Count+headings.Count-first+(summary==null?1:2)>29){
                    pages.Add([]);
                    first=Math.Max(0,headings.Count-28);
                }
                for(int i=first;i<headings.Count;i++)
                    pages[^1].Add((headings[i].title+(i<common?"（续）":""),null,headings[i].summary,i));
            }
            pages[^1].Add((row.S("title"),row,summary,headings.Count+row.I("depth")));
        }
        using Stream file=path==null?Stream.Null:File.Create(path);
        var offsets = new List<long> { 0 };
        void Emit(string text) => file.Write(Encoding.ASCII.GetBytes(text));
        void Begin() { offsets.Add(file.Position); Emit($"{offsets.Count - 1} 0 obj\n"); }
        Emit("%PDF-1.4\n"); Begin(); Emit("<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");
        Begin(); Emit("<< /Type /Pages /Count " + pages.Count + " /Kids [" + string.Join(" ", pages.Select((_, i) => $"{3 + 3 * i} 0 R")) + "] >>\nendobj\n");
        var start = doc.Day("start"); double days = Math.Max(1, (doc.Day("end") - start).Days + 1);
        var basePlan = doc.Obj("plan").Obj("baseline");
        bool showBase = !isBrief && basePlan.Count > 0 && doc.Obj("style").B("showBaseline");
        DateTime end = doc.Day("end");
        void Include(DateTime date) { if(date < start) start=date; if(date > end) end=date; }
        foreach(var row in rows){
            if(row["phaseSummary"]!=null)continue;
            if(row["due"]!=null)Include(row.Day("due",end));
            if(showBase && basePlan.Obj("dates")[row.S("id")] is O original){
                Include(original.Day("start",start));Include(original.Day("end",end));
            }
        }
        days = Math.Max(7,(end-start).Days+3); start = start.AddDays(-1);
        int chart = isBrief ? 470 : 707;
        int fontId = 3+pages.Count*3;
        using var source = Application.GetResourceStream(new Uri("Logo.png", UriKind.Relative))!.Stream;
        var logo = BitmapFrame.Create(source);
        var logoVisual = new DrawingVisual();
        using (var logoDC=logoVisual.RenderOpen()) { logoDC.DrawRectangle(Brushes.White,null,new(0,0,96,96)); logoDC.DrawImage(logo,new(0,0,96,96)); }
        var bmp = new RenderTargetBitmap(96,96,96,96,PixelFormats.Pbgra32); bmp.Render(logoVisual);
        var enc = new JpegBitmapEncoder { QualityLevel=96 }; enc.Frames.Add(BitmapFrame.Create(bmp));
        using var jpg = new MemoryStream(); enc.Save(jpg);
        for (int n = 0; n < pages.Count; n++)
        {
            if(preview!=null&&n!=target)continue;
            var page=preview==null?null:new DrawingGroup();
            var stream = new StringBuilder();
            {
                using var drawing=page?.Open();
                void Box(double x, double y, double width, double height, Brush brush)
                {
                    if(width<=0||height<=0)return;
                    if(drawing!=null){drawing.DrawRectangle(brush,null,new Rect(x,y,width,height));return;}
                    stream.AppendLine($"{ColorOp(brush)}{N(x)} {N(h-y-height)} {N(width)} {N(height)} re f");
                }
                void Label(string txt, double x, double y, double width, double size = 11, Brush? color = null, bool bold = false)
                {
                    if(string.IsNullOrEmpty(txt)) return;
                    txt=txt.Replace('\n',' ').Replace('\r',' ');
                    var f = new FormattedText(txt, CultureInfo.CurrentCulture, FlowDirection.LeftToRight, new Typeface(Face, FontStyles.Normal, bold ? FontWeights.Bold : FontWeights.Normal, FontStretches.Normal), size, color ?? Ink, 2) { MaxTextWidth=width, MaxLineCount=1, Trimming=TextTrimming.CharacterEllipsis };
                    if(drawing!=null){drawing.DrawText(f,new Point(x,y));return;}
                    var path=f.BuildGeometry(new Point(x,y)).GetFlattenedPathGeometry(0.045,ToleranceType.Absolute);
                    stream.Append(ColorOp(color ?? Ink));
                    void PointOp(Point pt, string op) { stream.Append(N(pt.X)).Append(' ').Append(N(h-pt.Y)).Append(op); }
                    foreach (var part in path.Figures)
                    {
                        PointOp(part.StartPoint," m ");
                        foreach(var seg in part.Segments)
                        {
                            if(seg is LineSegment l) PointOp(l.Point," l ");
                            else if(seg is PolyLineSegment poly) foreach(var pt in poly.Points) PointOp(pt," l ");
                        }
                        stream.AppendLine("h");
                    }
                    stream.AppendLine(path.FillRule==FillRule.EvenOdd ? "f*" : "f");
                    string hex=Convert.ToHexString(Encoding.BigEndianUnicode.GetBytes(txt));
                    double scale=100*Math.Min(width,f.WidthIncludingTrailingWhitespace)/(size*txt.Length);
                    stream.AppendLine($"BT /F {N(size)} Tf 3 Tr {N(scale)} Tz {N(x)} {N(h-y-f.Baseline)} Td <{hex}> Tj ET");
                }
                Box(0, 0, w, h, Paper);
                drawing?.DrawImage(bmp,new Rect(22,16,38,38));
                stream.AppendLine($"q 38 0 0 38 22 {h-54} cm /Im Do Q");
                Label(doc.Obj("plan").S("name"), 67, 18, w - 340, 20, Ink, true);
                Label("APlus Project    /    " + (isBrief ? "里程碑简报" : "项目计划"), w - 228, 24, 215, 13, Blue, true);
                Label($"{doc.S("start")}    —    {doc.S("end")}       {doc.I("workdays")} 个工作日     /     {taskCount} 项", 27, 59, 590, 12, Sub);
                Box(25, 85, w - 50, 25, Stage);
                Label("序号", 34, 90, 44); Label(isBrief ? "里程碑" : "任务名称", 78, 90, 200);
                if (!isBrief) { if(showOwners) Label("责任人", 268,90,64); Label("工期",335,90,46); Label("开始",383,90,79); Label("结束",463,90,79); Label("前置任务",543,90,106); Label("进度",653,90,52); }
                else Label("日期", 360, 90, 100);
                double scale = (w - chart - 36) / days;
                for (int col = 0; col < 6; col++)
                {
                    var x = chart + col * (w - chart - 36) / 6.0;
                    Label(start.AddDays(Math.Floor(col * days / 6)).ToString("MM/dd"), x + 3, 90, 54, 10, Sub);
                    Box(x, 110, 0.6, pages[n].Count * 23, Rule);
                }
                double y = 110;
                foreach (var (title,t,summary,depth) in pages[n])
                {
                    double indent=8*Math.Min(7,depth),titleWidth=(isBrief?270:showOwners?185:252)-indent;
                    if(summary!=null){
                        Box(25,y,w-50,23,Stage);Box(25,y,2.5,23,Blue);
                        Label(t.S("row"),36,y+4,39,11,Sub,true);
                        Label(title,78+indent,y+4,titleWidth,10.5,Ink,true);
                        if(isBrief)Label(summary.S("end","待排"),360,y+4,103);
                        else{
                            Label(summary["duration"]==null?"—":summary.S("duration")+" 天",335,y+4,46,10,Ink,true);
                            Label(summary.S("start","待排"),383,y+4,78,10,Ink,true);
                            Label(summary.S("end","—"),463,y+4,78,10,Ink,true);
                            Label(summary.S("progress")+"%",653,y+4,52,10,Ink,true);
                        }
                        if(summary["start"]!=null){
                            double x=chart+(summary.Day("start")-start).Days*scale;
                            double width=Math.Max(4,((summary.Day("end")-summary.Day("start")).Days+1)*scale-1);
                            Box(x,y+7.5,width,8,C(0xc8cfda));
                            Box(x,y+7.5,width*summary.I("progress")/100,8,Sub);
                        }
                    }
                    else if(t!=null)
                    {
                        Label(t.S("row"),36,y+4,39,11,Sub);
                        Label(title,78+indent,y+4,titleWidth,10.5,Ink,t.I("duration")==0);
                        if (isBrief) Label(t.S("end"), 360, y + 4, 103);
                        else {
                            if(showOwners)Label(t.S("owner"),268,y+4,63,10);
                            Label(t.S("duration")+" 天",335,y+4,46,10);
                            Label(t.S("start",t.S("scheduling","待排")),383,y+4,78,10); Label(t.S("end","—"),463,y+4,78,10);
                            Label(t.S("rowPred"),543,y+4,106,10);
                            Label(t["progress"]==null ? "—" : t.S("progress")+"%",653,y+4,52,10,t.I("progress")==100 ? Done : Blue);
                            if (t["due"]!=null) Box(chart+((t.Day("due")-start).Days+.5)*scale,y+2,1.5,19,C(0xf79116));
                        }
                        if (t["start"] != null)
                        {
                            double x = chart + (t.Day("start") - start).Days * scale, width = Math.Max(2, ((t.Day("end") - t.Day("start")).Days + 1) * scale - 1);
                            var col = t.B("critical") && doc.Obj("style").B("critical", true) ? Risk : Blue;
                            if (t.I("duration") == 0) Label("◆", x + scale * .5 - 6, y + 2, 25, 14, col);
                            else { Box(x, y + 6, width, 10, C(0xb8d0ff)); Box(x, y + 6, width * t.I("progress") / 100, 10, t.I("progress") == 100 ? Done : Blue); if (col == Risk) Box(x, y + 17, width, 1.6, Risk); }
                            var baseline = doc.Obj("plan").Obj("baseline").Obj("dates").Obj(t.S("id"));
                            if (baseline.Count > 0 && showBase) Box(chart + Math.Max(0, (baseline.Day("start") - start).Days) * scale, y + 20, ((baseline.Day("end") - baseline.Day("start")).Days + 1) * scale, 1.6, Sub);
                        }
                    }
                    y += 23; Box(25, y, w - 50, .6, Rule);
                }
                Label("APlus Project", 26, h - 34, 300, 11, Sub);
                Label($"{n + 1}  /  {pages.Count}", w - 105, h - 34, 82, 11, Sub);
            }
            if(page!=null){preview!(new DrawingImage(page),pages.Count);return;}
            int idx = 3 + n * 3;
            Begin(); Emit($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {w} {h}] /Resources << /Font << /F {fontId} 0 R >> /XObject << /Im {idx + 2} 0 R >> >> /Contents {idx + 1} 0 R >>\nendobj\n");
            using var buffer=new MemoryStream();
            using(var z=new System.IO.Compression.ZLibStream(buffer,System.IO.Compression.CompressionLevel.Fastest,true)) z.Write(Encoding.ASCII.GetBytes(stream.ToString()));
            Begin(); Emit($"<< /Filter /FlateDecode /Length {buffer.Length} >>\nstream\n"); buffer.WriteTo(file); Emit("\nendstream\nendobj\n");
            Begin(); Emit($"<< /Type /XObject /Subtype /Image /Width 96 /Height 96 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {jpg.Length} >>\nstream\n");
            jpg.WriteTo(file); Emit("\nendstream\nendobj\n");
        }
        Begin(); Emit($"<< /Type /Font /Subtype /Type0 /BaseFont /STSong-Light /Encoding /Identity-H /DescendantFonts [{fontId+1} 0 R] /ToUnicode {fontId+2} 0 R >>\nendobj\n");
        Begin(); Emit("<< /Type /Font /Subtype /CIDFontType0 /BaseFont /STSong-Light /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /DW 1000 /FontDescriptor << /Type /FontDescriptor /FontName /STSong-Light /Flags 6 /FontBBox [-25 -254 1000 880] /ItalicAngle 0 /Ascent 880 /Descent -120 /CapHeight 700 /StemV 80 >> >>\nendobj\n");
        string cmap="/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n/CMapName /APUnicode def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n"+string.Concat(Enumerable.Range(0,4).Select(i=>"64 beginbfrange\n"+string.Concat(Enumerable.Range(i*64,64).Select(j=>$"<{j:X2}00> <{j:X2}FF> <{j:X2}00>\n"))+"endbfrange\n"))+"endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n";
        Begin(); Emit($"<< /Length {cmap.Length} >>\nstream\n{cmap}endstream\nendobj\n");
        long xref = file.Position; Emit($"xref\n0 {offsets.Count}\n0000000000 65535 f \n");
        foreach (long at in offsets.Skip(1)) Emit($"{at:D10} 00000 n \n");
        Emit($"trailer\n<< /Size {offsets.Count} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
    }
}
