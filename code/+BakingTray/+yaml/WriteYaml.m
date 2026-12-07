function result = WriteYaml(filename,data)
    % Write a MATLAB variable to a YAML file
    %
    % function result = BakingTray.yaml.WriteYaml(filename,data)
    %
    % Purpose
    % Write data to a YAML file. This is pure MATLAB, so there are no Java class path
    % problems. A collection that contains only scalar values is written on one line,
    % e.g. {X: 1.0, Y: 2.0}. Other collections are written one item per line.
    %
    % Inputs
    % filename - path to the file to write. If empty, nothing is written and the YAML
    %            is returned as a string instead.
    % data - structure, cell array, numeric, logical, or character array. Empty values
    %        are written as []. Column vectors and matrices are written row by row.
    %
    % Outputs
    % result - the YAML string if filename is empty. Otherwise empty.
    %
    % Also see:
    %  BakingTray.yaml.ReadYaml


    node = toNode(data);

    if strcmp(node.type,'scalar')
        outputLines = {scalarText(node,false)};
    elseif isFlow(node)
        outputLines = {flowText(node,0,2)};
    else
        outputLines = blockLines(node,0);
    end

    output = [strjoin(outputLines,newline), newline];
    if ispc
        output = strrep(output,newline,sprintf('\r\n'));
    end


    result = [];
    if isempty(filename)
        result = output;
        return
    end

    fid = fopen(filename,'w','n','UTF-8');
    if fid<0
        error('BakingTray:yaml:write','Can not open %s for writing',filename)
    end
    fwrite(fid,output,'char');
    fclose(fid);

end %WriteYaml



% - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
% Convert the data into a tree of nodes. Each node is a scalar, a sequence, or a mapping.

function node = toNode(data)
    node = struct('type','seq', 'value',[], 'keys',[], 'items',[]);
    node.items = {};

    if isa(data,'string') && isscalar(data)
        data = char(data);
    end

    if ~(ischar(data) || iscell(data) || isstruct(data) || isnumeric(data) || islogical(data))
        error('BakingTray:yaml:write','Cannot handle type: %s',class(data))
    end

    if isstruct(data) && isscalar(data)
        node.type = 'map';
        node.keys = fieldnames(data);
        node.items = cellfun(@(f) toNode(data.(f)), node.keys, 'UniformOutput', false);
    elseif isempty(data)
        return %An empty sequence
    elseif ischar(data) || (~iscell(data) && isscalar(data))
        node.type = 'scalar';
        node.value = data;
    elseif ndims(data)>2
        error('BakingTray:yaml:write','Cannot handle arrays with more than two dimensions')
    elseif size(data,1)==1
        node.items = cell(1,size(data,2));
        for ii=1:size(data,2)
            node.items{ii} = toNode(element(data,ii));
        end
    else
        % Column vectors and matrices are written as a sequence of rows
        node.items = cell(1,size(data,1));
        for ii=1:size(data,1)
            thisRow = data(ii,:);
            if iscell(thisRow) && isscalar(thisRow) && iscell(thisRow{1})
                thisRow = thisRow{1};
            end
            node.items{ii} = rowNode(thisRow);
        end
    end
end %toNode


function node = rowNode(thisRow)
    % A row of a matrix is always a sequence, even if it has only one element
    node = struct('type','seq', 'value',[], 'keys',[], 'items',[]);
    node.items = cell(1,length(thisRow));
    for ii=1:length(thisRow)
        node.items{ii} = toNode(element(thisRow,ii));
    end
end


function out = element(data,index)
    if iscell(data)
        out = data{index};
    else
        out = data(index);
    end
end



% - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
% Convert the tree of nodes to text

function tf = isFlow(node)
    % Collections that contain only scalars are written on one line
    tf = all(cellfun(@(x) strcmp(x.type,'scalar'), node.items));
end


function out = blockLines(node,indent)
    % Return a cell array of lines for a block mapping or block sequence
    out = {};
    pad = repmat(' ',1,indent);

    for ii=1:length(node.items)
        child = node.items{ii};

        if strcmp(node.type,'map')
            prefix = [pad, stringText(node.keys{ii},false), ':'];

            if strcmp(child.type,'scalar')
                out{end+1} = [prefix, ' ', scalarText(child,false)];
            elseif isFlow(child)
                out{end+1} = [prefix, ' ', flowText(child,length(prefix)+1,indent+2)];
            else
                childIndent = indent;
                if strcmp(child.type,'map')
                    childIndent = indent+2;
                end
                out = [out, {prefix}, blockLines(child,childIndent)];
            end

        else
            prefix = [pad,'- '];

            if strcmp(child.type,'scalar')
                out{end+1} = [prefix, scalarText(child,false)];
            elseif isFlow(child)
                out{end+1} = [prefix, flowText(child,length(prefix),indent+2)];
            else
                % The first line of the nested collection goes after the dash
                childLines = blockLines(child,indent+2);
                childLines{1} = [prefix, childLines{1}(indent+3:end)];
                out = [out, childLines];
            end
        end
    end %for
end %blockLines


function out = flowText(node,startColumn,indent)
    % Return [a, b] or {a: 1, b: 2}, wrapping lines that grow beyond 80 characters
    maxWidth = 80;
    isMapping = strcmp(node.type,'map');

    if isMapping
        out = '{';
        closer = '}';
    else
        out = '[';
        closer = ']';
    end
    thisColumn = startColumn+1;

    for ii=1:length(node.items)
        item = scalarText(node.items{ii},true);
        if isMapping
            item = [stringText(node.keys{ii},true), ': ', item];
        end

        if ii>1
            out(end+1) = ',';
            thisColumn = thisColumn+1;
        end

        if thisColumn>maxWidth
            out = [out, newline, repmat(' ',1,indent)];
            thisColumn = indent;
        elseif ii>1
            out(end+1) = ' ';
            thisColumn = thisColumn+1;
        end

        out = [out,item];
        thisColumn = thisColumn+length(item);
    end %for

    out(end+1) = closer;
end %flowText


function out = scalarText(node,inFlow)
    value = node.value;

    if ischar(value)
        if size(value,1)~=1
            error('BakingTray:yaml:write','Cannot handle multi-row character arrays')
        end
        out = stringText(value,inFlow);
    elseif islogical(value)
        words = {'false','true'};
        out = words{value+1};
    elseif isinteger(value)
        out = sprintf('%d',value);
    else
        out = numberText(double(value));
    end
end %scalarText


function out = numberText(x)
    % Format a double with the fewest digits that read back as the same value.
    % Whole numbers keep a ".0" and very large or small numbers use an exponent.
    if isnan(x)
        out = '.NaN';
        return
    elseif isinf(x)
        out = '.inf';
        if x<0
            out = '-.inf';
        end
        return
    elseif x==0
        out = '0.0';
        return
    end

    for nDigits=1:17
        str = sprintf('%.*e',nDigits-1,x);
        if str2double(str)==x
            break
        end
    end

    parts = strsplit(str,'e');
    mantissa = regexprep(parts{1},'(\.\d*?)0+$','$1');
    mantissa = regexprep(mantissa,'\.$','');
    exponent = str2double(parts{2});

    if exponent>=-3 && exponent<7
        out = sprintf('%.*f', max(nDigits-1-exponent,1), x);
        out = regexprep(out,'(\.\d+?)0+$','$1');
    else
        if ~any(mantissa=='.')
            mantissa = [mantissa,'.0'];
        end
        out = sprintf('%sE%d',mantissa,exponent);
    end
end %numberText


function out = stringText(str,inFlow)
    % Quote a string only if it would not otherwise be read back as the same string

    if any(str<32 | str==127)
        % Control characters need a double quoted string with escapes
        out = strrep(str,'\','\\');
        out = strrep(out,'"','\"');
        out = strrep(out,newline,'\n');
        out = strrep(out,char(13),'\r');
        out = strrep(out,char(9),'\t');
        for c = unique(out(out<32 | out==127))
            out = strrep(out,c,sprintf('\\x%02X',double(c)));
        end
        out = ['"',out,'"'];
        return
    end

    isDate = ~isempty(regexp(str,'^\d{4}-\d\d?-\d\d?($|[Tt \t])','once'));

    needsQuotes = isempty(str) || ...
        ~ischar(resolveScalar(str)) || ...
        isDate || ...
        any(strcmp(str,{'<<','='})) || ...
        str(1)==' ' || str(end)==' ' || str(end)==':' || ...
        any(str(1)==',[]{}#&*!|>''"%@`') || ...
        ~isempty(regexp(str,'^([-?:]( |$)|---|\.\.\.)|: | #','once')) || ...
        (inFlow && any(ismember(str,',?[]{}:')));

    if needsQuotes
        out = ['''', strrep(str,'''',''''''), ''''];
    else
        out = str;
    end
end %stringText
